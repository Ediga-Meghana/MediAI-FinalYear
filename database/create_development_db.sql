-- Run as a local MySQL administrator. Never modify mediai_db.
-- Replace REPLACE_WITH_YOUR_OWN_PASSWORD before executing the CREATE USER line.
CREATE DATABASE IF NOT EXISTS mediai_sprint_dev CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'mediai_sprint'@'localhost' IDENTIFIED BY 'REPLACE_WITH_YOUR_OWN_PASSWORD';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, REFERENCES, DROP ON mediai_sprint_dev.* TO 'mediai_sprint'@'localhost';
-- Flyway runs the migration automatically at first backend startup.
