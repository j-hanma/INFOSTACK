-- =====================================================================
-- InfoStack merged database schema (plain PHP backend)
-- Works on MySQL 8.0.16+ and MariaDB 10.5+
--
-- Run this on an EMPTY database. It never drops anything, so it stops
-- with "table already exists" instead of deleting your data.
-- If you already imported an old version and do not need its data,
-- run this yourself first (it deletes everything in infostack):
--     DROP DATABASE infostack;
--
-- Two separate ideas, two separate columns:
--   approved_emails.person_type = who someone is     (student / teacher)
--   users.role                  = what they can do   (reader / author / admin)
-- =====================================================================

CREATE DATABASE IF NOT EXISTS infostack
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;
USE infostack;

-- =====================================================================
-- PART 1: ACCOUNTS AND LOGIN
-- =====================================================================

-- The only place email, full name and person type are stored.
CREATE TABLE approved_emails (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  email        VARCHAR(255) NOT NULL,
  full_name    VARCHAR(120) NOT NULL,
  person_type  ENUM('student','teacher') NOT NULL,
  student_id   VARCHAR(64)  NULL,
  is_approved  BOOLEAN      NOT NULL DEFAULT 1,
  created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY approved_emails_email_unique (email),
  UNIQUE KEY approved_emails_student_id_unique (student_id),
  KEY approved_emails_type_index (person_type, is_approved)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- To remove someone, set is_active = 0. Do not delete the row.
CREATE TABLE users (
  id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  approved_email_id   BIGINT UNSIGNED NOT NULL,
  username            VARCHAR(30)  CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL,
  password_hash       VARCHAR(255) NOT NULL,              -- from PHP password_hash()
  role                ENUM('reader','author','admin') NOT NULL DEFAULT 'reader',
  is_trusted_author   BOOLEAN      NOT NULL DEFAULT 0,
  department          VARCHAR(120) NOT NULL,
  batch_year          SMALLINT UNSIGNED NULL,             -- NULL for teachers
  bio                 TEXT         NULL,
  telegram_handle     VARCHAR(64)  NULL,
  github_handle       VARCHAR(64)  NULL,
  is_active           BOOLEAN      NOT NULL DEFAULT 1,
  email_verified_at   DATETIME     NULL,
  failed_login_count  INT UNSIGNED NOT NULL DEFAULT 0,
  locked_until        DATETIME     NULL,
  created_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY users_approved_email_unique (approved_email_id),
  UNIQUE KEY users_username_unique (username),
  KEY users_role_active_index (role, is_active),
  KEY users_department_index (department),
  CONSTRAINT users_approved_email_fk FOREIGN KEY (approved_email_id)
    REFERENCES approved_emails (id) ON DELETE RESTRICT,
  CONSTRAINT users_username_format  CHECK (username REGEXP '^[a-z0-9_]{3,30}$'),
  CONSTRAINT users_batch_year_range CHECK (batch_year BETWEEN 1990 AND 2100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- token_hash columns hold hash('sha256', $token). Never store the raw token.
CREATE TABLE email_verifications (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id     BIGINT UNSIGNED NOT NULL,
  token_hash  CHAR(64)  NOT NULL,
  expires_at  DATETIME  NOT NULL,
  used_at     DATETIME  NULL,
  created_at  DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY email_verifications_token_unique (token_hash),
  KEY email_verifications_user_index (user_id, expires_at),
  CONSTRAINT email_verifications_user_fk FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE password_resets (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id     BIGINT UNSIGNED NOT NULL,
  token_hash  CHAR(64)  NOT NULL,
  expires_at  DATETIME  NOT NULL,
  used_at     DATETIME  NULL,
  created_at  DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY password_resets_token_unique (token_hash),
  KEY password_resets_user_index (user_id, expires_at),
  CONSTRAINT password_resets_user_fk FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE user_sessions (
  id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id           BIGINT UNSIGNED NOT NULL,
  token_hash        CHAR(64)     NOT NULL,
  ip_address        VARCHAR(45)  NULL,
  user_agent        VARCHAR(500) NULL,
  last_activity_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at        DATETIME     NOT NULL,
  created_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY user_sessions_token_unique (token_hash),
  KEY user_sessions_user_index (user_id),
  KEY user_sessions_expires_index (expires_at),
  CONSTRAINT user_sessions_user_fk FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE rate_limits (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  bucket_key    VARCHAR(191) NOT NULL,
  window_start  DATETIME     NOT NULL,
  hit_count     INT UNSIGNED NOT NULL DEFAULT 1,
  PRIMARY KEY (id),
  UNIQUE KEY rate_limits_bucket_window_unique (bucket_key, window_start),
  KEY rate_limits_window_index (window_start)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- PART 2: CONTENT
-- =====================================================================

CREATE TABLE categories (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  slug         VARCHAR(60)  NOT NULL,
  name         VARCHAR(80)  NOT NULL,
  description  VARCHAR(255) NULL,
  sort_order   INT          NOT NULL DEFAULT 0,
  created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY categories_slug_unique (slug)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Workflow: draft -> pending -> published, or pending -> rejected.
-- Trusted authors may go straight from draft to published.
-- Like and comment counts come from the article_stats view.
CREATE TABLE articles (
  id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  author_id         BIGINT UNSIGNED NOT NULL,
  category_id       BIGINT UNSIGNED NOT NULL,
  slug              VARCHAR(160) NOT NULL,
  title             VARCHAR(120) NOT NULL,
  excerpt           VARCHAR(300) NOT NULL,
  body_markdown     MEDIUMTEXT   NOT NULL,
  tags              VARCHAR(255) NOT NULL DEFAULT '',
  cover_image_url   VARCHAR(500) NULL,
  status            ENUM('draft','pending','published','rejected','removed') NOT NULL DEFAULT 'draft',
  rejection_reason  VARCHAR(500) NULL,
  is_featured       BOOLEAN      NOT NULL DEFAULT 0,
  reading_minutes   SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  published_at      DATETIME     NULL,
  created_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY articles_slug_unique (slug),
  KEY articles_status_published_index (status, published_at),
  KEY articles_category_published_index (category_id, published_at),
  KEY articles_author_status_index (author_id, status),
  KEY articles_featured_index (is_featured, published_at),
  FULLTEXT KEY articles_search_fulltext (title, excerpt, body_markdown, tags),
  CONSTRAINT articles_author_fk   FOREIGN KEY (author_id)   REFERENCES users (id)      ON DELETE RESTRICT,
  CONSTRAINT articles_category_fk FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- parent_id is NULL for a top-level comment, or the id of a top-level comment.
-- To delete a comment, set status = 'removed'.
CREATE TABLE comments (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  article_id  BIGINT UNSIGNED NOT NULL,
  author_id   BIGINT UNSIGNED NOT NULL,
  parent_id   BIGINT UNSIGNED NULL,
  body        VARCHAR(2000) NOT NULL,
  status      ENUM('visible','removed') NOT NULL DEFAULT 'visible',
  created_at  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY comments_article_index (article_id, created_at),
  KEY comments_parent_index (parent_id),
  KEY comments_author_index (author_id),
  CONSTRAINT comments_article_fk FOREIGN KEY (article_id) REFERENCES articles (id) ON DELETE CASCADE,
  CONSTRAINT comments_author_fk  FOREIGN KEY (author_id)  REFERENCES users (id)    ON DELETE RESTRICT,
  CONSTRAINT comments_parent_fk  FOREIGN KEY (parent_id)  REFERENCES comments (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE article_likes (
  user_id     BIGINT UNSIGNED NOT NULL,
  article_id  BIGINT UNSIGNED NOT NULL,
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, article_id),
  KEY article_likes_article_index (article_id, created_at),
  CONSTRAINT article_likes_user_fk    FOREIGN KEY (user_id)    REFERENCES users (id)    ON DELETE CASCADE,
  CONSTRAINT article_likes_article_fk FOREIGN KEY (article_id) REFERENCES articles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE bookmarks (
  user_id     BIGINT UNSIGNED NOT NULL,
  article_id  BIGINT UNSIGNED NOT NULL,
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, article_id),
  KEY bookmarks_article_index (article_id),
  CONSTRAINT bookmarks_user_fk    FOREIGN KEY (user_id)    REFERENCES users (id)    ON DELETE CASCADE,
  CONSTRAINT bookmarks_article_fk FOREIGN KEY (article_id) REFERENCES articles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE follows (
  follower_id  BIGINT UNSIGNED NOT NULL,
  author_id    BIGINT UNSIGNED NOT NULL,
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (follower_id, author_id),
  KEY follows_author_index (author_id),
  CONSTRAINT follows_follower_fk FOREIGN KEY (follower_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT follows_author_fk   FOREIGN KEY (author_id)   REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT follows_not_self    CHECK (follower_id <> author_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Fill in exactly one of article_id or comment_id.
CREATE TABLE reports (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  reporter_id  BIGINT UNSIGNED NOT NULL,
  article_id   BIGINT UNSIGNED NULL,
  comment_id   BIGINT UNSIGNED NULL,
  reason       ENUM('spam','harassment','misinformation','inappropriate','other') NOT NULL,
  details      VARCHAR(1000) NULL,
  status       ENUM('open','dismissed','resolved') NOT NULL DEFAULT 'open',
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY reports_one_per_user_article (reporter_id, article_id),
  UNIQUE KEY reports_one_per_user_comment (reporter_id, comment_id),
  KEY reports_status_index (status, created_at),
  KEY reports_article_index (article_id),
  KEY reports_comment_index (comment_id),
  CONSTRAINT reports_reporter_fk FOREIGN KEY (reporter_id) REFERENCES users (id)    ON DELETE CASCADE,
  CONSTRAINT reports_article_fk  FOREIGN KEY (article_id)  REFERENCES articles (id) ON DELETE CASCADE,
  CONSTRAINT reports_comment_fk  FOREIGN KEY (comment_id)  REFERENCES comments (id) ON DELETE CASCADE,
  CONSTRAINT reports_exactly_one_item CHECK ((article_id IS NULL) <> (comment_id IS NULL))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- PART 3: SEED DATA (the six fixed categories)
-- =====================================================================
INSERT INTO categories (slug, name, description, sort_order) VALUES
  ('campus-life',          'Campus Life',            'Everyday life on campus.',               1),
  ('academics',            'Academics',              'Courses, study advice and research.',    2),
  ('clubs-events',         'Clubs & Events',         'Club news and campus events.',           3),
  ('student-voices',       'Student Voices',         'Opinions and personal stories.',         4),
  ('career-opportunities', 'Career & Opportunities', 'Internships, jobs and growth.',          5),
  ('tech-innovation',      'Tech & Innovation',      'Technology and student projects.',       6);

-- =====================================================================
-- PART 4: VIEWS (read these from PHP like normal tables)
-- =====================================================================

-- User plus email, name and type. Leaves out the password hash.
-- Contains emails, so do not send every column to the public.
CREATE VIEW user_profiles AS
SELECT u.id, a.email, a.full_name, a.person_type, a.student_id,
       u.username, u.role, u.is_trusted_author, u.department, u.batch_year,
       u.bio, u.telegram_handle, u.github_handle,
       (u.email_verified_at IS NOT NULL)      AS is_verified,
       (u.is_active = 1 AND a.is_approved = 1) AS is_enabled,
       u.created_at
FROM users u
JOIN approved_emails a ON a.id = u.approved_email_id;

-- Live counts, so they can never be wrong.
CREATE VIEW article_stats AS
SELECT ar.id AS article_id,
       (SELECT COUNT(*) FROM article_likes l WHERE l.article_id = ar.id) AS like_count,
       (SELECT COUNT(*) FROM comments c
         WHERE c.article_id = ar.id AND c.status = 'visible') AS comment_count
FROM articles ar;

-- =====================================================================
-- PART 5: TRIGGERS (replies go one level deep, on the same article)
-- phpMyAdmin and the mysql command line both understand DELIMITER.
-- =====================================================================
DELIMITER $$
CREATE TRIGGER comments_check_insert
BEFORE INSERT ON comments
FOR EACH ROW
BEGIN
  DECLARE p_parent  BIGINT UNSIGNED;
  DECLARE p_article BIGINT UNSIGNED;
  IF NEW.parent_id IS NOT NULL THEN
    SELECT parent_id, article_id INTO p_parent, p_article
      FROM comments WHERE id = NEW.parent_id;
    IF p_parent IS NOT NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Replies cannot be nested more than one level';
    END IF;
    IF p_article <> NEW.article_id THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Reply must belong to the same article as its parent';
    END IF;
  END IF;
END$$

CREATE TRIGGER comments_check_update
BEFORE UPDATE ON comments
FOR EACH ROW
BEGIN
  IF NOT (NEW.parent_id <=> OLD.parent_id) OR NEW.article_id <> OLD.article_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A comment cannot be moved after it is posted';
  END IF;
END$$
DELIMITER ;

-- =====================================================================
-- QUERIES FOR PHP (use PDO prepared statements)
--
-- Register. If 0 rows are inserted, the email is not approved:
--   INSERT INTO users (approved_email_id, username, password_hash, department, batch_year)
--   SELECT id, ?, ?, ?, ? FROM approved_emails WHERE email = ? AND is_approved = 1;
--
-- Log in. Then check the result with password_verify():
--   SELECT u.id, u.password_hash, u.role
--   FROM users u JOIN approved_emails a ON a.id = u.approved_email_id
--   WHERE a.email = ? AND a.is_approved = 1 AND u.is_active = 1
--     AND u.email_verified_at IS NOT NULL
--     AND (u.locked_until IS NULL OR u.locked_until < NOW());
--
-- First admin: add their email to approved_emails, register normally, then:
--   UPDATE users SET role = 'admin' WHERE username = 'their_username';
-- =====================================================================