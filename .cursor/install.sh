#!/usr/bin/env bash
# Idempotent Cloud Agent bootstrap for the AI Agent Laravel application.
# Safe to run repeatedly and against a cached / partially prepared checkout.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
echo "==> Bootstrapping AI Agent in ${ROOT}"

# 1. System toolchain: PHP 8.3 CLI + extensions and Composer.
#    Installed only when missing so re-runs are fast and idempotent.
PHP_PACKAGES=(
  php8.3-cli php8.3-common php8.3-mbstring php8.3-xml php8.3-curl
  php8.3-sqlite3 php8.3-bcmath php8.3-intl php8.3-gd php8.3-zip php8.3-mysql
  unzip
)

if ! command -v php >/dev/null 2>&1; then
  echo "==> Installing PHP 8.3 and extensions"
  sudo apt-get update -y
  sudo apt-get install -y --no-install-recommends "${PHP_PACKAGES[@]}"
fi

if ! command -v composer >/dev/null 2>&1; then
  echo "==> Installing Composer"
  EXPECTED_SIG="$(curl -fsSL https://composer.github.io/installer.sig)"
  php -r "copy('https://getcomposer.org/installer', '/tmp/composer-setup.php');"
  ACTUAL_SIG="$(php -r "echo hash_file('sha384', '/tmp/composer-setup.php');")"
  if [ "$EXPECTED_SIG" != "$ACTUAL_SIG" ]; then
    echo "!! Composer installer signature mismatch" >&2
    rm -f /tmp/composer-setup.php
    exit 1
  fi
  sudo php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
  rm -f /tmp/composer-setup.php
fi

php -v
composer --version

# 2. Environment file. Guard against a missing .env.example so the script
#    still works even if that file is not present in the checkout.
if [ ! -f .env ]; then
  if [ -f .env.example ]; then
    echo "==> Creating .env from .env.example"
    cp .env.example .env
  else
    echo "==> Creating minimal .env"
    printf 'APP_NAME="AI Agent"\nAPP_ENV=local\nAPP_KEY=\nAPP_DEBUG=true\nAPP_URL=http://localhost\nDB_CONNECTION=sqlite\n' > .env
  fi
fi

# 3. PHP dependencies.
echo "==> Installing PHP dependencies"
composer install --no-interaction --prefer-dist --no-progress

# 4. Application key (generated once, kept on re-runs).
if ! grep -q '^APP_KEY=base64:' .env; then
  echo "==> Generating application key"
  php artisan key:generate --force
fi

# 5. SQLite database file.
if [ ! -f database/database.sqlite ]; then
  echo "==> Creating SQLite database"
  touch database/database.sqlite
fi

# 6. Database schema + demo data (idempotent seeders).
echo "==> Running migrations and seeders"
php artisan migrate --force
php artisan db:seed --force

# 7. Frontend dependencies + production asset build.
echo "==> Installing Node dependencies"
if [ -f package-lock.json ]; then
  npm ci
else
  npm install
fi

echo "==> Building frontend assets"
npm run build

# 8. Storage symlink for public file access (safe to re-run).
if [ ! -e public/storage ]; then
  php artisan storage:link
fi

echo "==> Bootstrap complete"
