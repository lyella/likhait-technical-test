-- Bootstrap databases for local Docker development.
--
-- Schema and seed data are owned by Rails (db/migrate + db/seeds.rb), so there is
-- a single source of truth. This script only ensures the databases exist and that
-- the application user can access the test database (used by `bundle exec rspec`).

CREATE DATABASE IF NOT EXISTS expense_system_development
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

CREATE DATABASE IF NOT EXISTS expense_system_test
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

GRANT ALL PRIVILEGES ON expense_system_test.* TO 'expense_user'@'%';
FLUSH PRIVILEGES;
