CREATE TABLE IF NOT EXISTS `jrmy_peds_grants` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `owner_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
    `owner_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
    `owner_name` VARCHAR(80) NOT NULL,
    `model` VARCHAR(64) COLLATE utf8mb4_bin NOT NULL,
    `label` VARCHAR(80) NOT NULL,
    `kind` VARCHAR(16) NOT NULL DEFAULT 'custom',
    `image` VARCHAR(512) DEFAULT NULL,
    `notes` VARCHAR(220) DEFAULT NULL,
    `granted_by_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
    `granted_by_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
    `granted_by_name` VARCHAR(80) NOT NULL,
    `granted_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    `revoked_at` TIMESTAMP NULL DEFAULT NULL,
    `revoked_by_identifier` VARCHAR(96) COLLATE utf8mb4_bin DEFAULT NULL,
    `revoked_by_name` VARCHAR(80) DEFAULT NULL,
    PRIMARY KEY (`id`),
    UNIQUE KEY `owner_model` (`owner_type`, `owner_identifier`, `model`),
    KEY `owner_active` (`owner_type`, `owner_identifier`, `revoked_at`),
    KEY `model_active` (`model`, `revoked_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `jrmy_peds_profiles` (
    `owner_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
    `owner_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
    `selected_grant_id` BIGINT UNSIGNED DEFAULT NULL,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`owner_type`, `owner_identifier`),
    KEY `selected_grant` (`selected_grant_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `jrmy_peds_audit` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `action` VARCHAR(24) NOT NULL,
    `actor_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
    `actor_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
    `actor_name` VARCHAR(80) NOT NULL,
    `target_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
    `target_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
    `target_name` VARCHAR(80) NOT NULL,
    `grant_id` BIGINT UNSIGNED DEFAULT NULL,
    `model` VARCHAR(64) COLLATE utf8mb4_bin DEFAULT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `target_history` (`target_type`, `target_identifier`, `created_at`),
    KEY `actor_history` (`actor_type`, `actor_identifier`, `created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
