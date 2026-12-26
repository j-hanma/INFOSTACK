<?php

return [
    // Only emails ending with this domain may register
    'campus_email_domain' => env('CAMPUS_EMAIL_DOMAIN', 'hu.edu'),
    'password_min_length' => 10,
    'cover_max_kb' => 5120,
    'login_max_attempts' => 5,
    'login_decay_minutes' => 15,
    'articles_per_page' => 12,
    'trending_days' => 7,
];