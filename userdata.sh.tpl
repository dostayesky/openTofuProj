#!/bin/bash
# ═══════════════════════════════════════════════════════════════
#  WordPress provisioning script (cloud-init / user_data)
#  Runs as root on first boot of the Ubuntu 24.04 instance.
#  Uses Apache2, PHP 8.3 (Ubuntu repo), MariaDB client.
#  WordPress connects to RDS MariaDB 11.x via private NIC.
# ═══════════════════════════════════════════════════════════════
set -euxo pipefail

# ── Variables injected by OpenTofu templatefile() ────────────
DB_HOST="${db_host}"
DB_NAME="${db_name}"
DB_USER="${db_user}"
DB_PASS="${db_password}"
BUCKET="${bucket_name}"
AWS_REGION="${region}"
WP_ADMIN_USER="${wp_admin_user}"
WP_ADMIN_PASS="${wp_admin_pass}"
WP_ADMIN_EMAIL="${wp_admin_email}"
EIP="${eip}"
INSTRUCTOR_KEY="${instructor_key}"

WP_DIR="/var/www/html"
PHP_VERSION="8.3"
MARIADB_CLIENT_VERSION="1:11.8.5+maria~ubu2404"   # pinned version in apt

# ── 1. System update ─────────────────────────────────────────
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y

# ── 2. Install MariaDB client (pinned 11.8.5 from mariadb repo)
curl -fsSL https://downloads.mariadb.com/MariaDB/mariadb_repo_setup \
  | bash -s -- --mariadb-server-version="mariadb-11.8"

apt-get install -y mariadb-client

# ── 3. Install Apache2 ───────────────────────────────────────
apt-get install -y apache2
a2enmod rewrite

# ── 4. Install PHP 8.3 (Ubuntu 24.04 noble ships php8.3) ────
apt-get install -y \
  php${PHP_VERSION} \
  php${PHP_VERSION}-mysql \
  php${PHP_VERSION}-curl \
  php${PHP_VERSION}-gd \
  php${PHP_VERSION}-mbstring \
  php${PHP_VERSION}-xml \
  php${PHP_VERSION}-xmlrpc \
  php${PHP_VERSION}-soap \
  php${PHP_VERSION}-intl \
  php${PHP_VERSION}-zip \
  php${PHP_VERSION}-imagick \
  libapache2-mod-php${PHP_VERSION}

# Confirm PHP version
php -v | grep "PHP ${PHP_VERSION}"

# ── 5. PHP tuning ────────────────────────────────────────────
PHP_INI="/etc/php/${PHP_VERSION}/apache2/php.ini"
sed -i 's/^upload_max_filesize.*/upload_max_filesize = 64M/' "$PHP_INI"
sed -i 's/^post_max_size.*/post_max_size = 64M/'             "$PHP_INI"
sed -i 's/^memory_limit.*/memory_limit = 256M/'              "$PHP_INI"
sed -i 's/^max_execution_time.*/max_execution_time = 300/'   "$PHP_INI"

# ── 6. Apache VHost ──────────────────────────────────────────
cat > /etc/apache2/sites-available/wordpress.conf <<'APACHECONF'
<VirtualHost *:80>
    DocumentRoot /var/www/html
    <Directory /var/www/html>
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog  ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
APACHECONF

a2dissite 000-default.conf
a2ensite wordpress.conf
systemctl enable apache2

# ── 7. Download & install WP-CLI ─────────────────────────────
curl -fsSL https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
  -o /usr/local/bin/wp
chmod +x /usr/local/bin/wp

# ── 8. Download WordPress ────────────────────────────────────
rm -rf "$WP_DIR"/*
wp core download --path="$WP_DIR" --allow-root

# ── 9. Configure wp-config.php ───────────────────────────────
wp config create \
  --path="$WP_DIR" \
  --dbname="$DB_NAME" \
  --dbuser="$DB_USER" \
  --dbpass="$DB_PASS" \
  --dbhost="$DB_HOST" \
  --allow-root

# Extra constants appended to wp-config.php (before "That's all")
WP_CONFIG="$WP_DIR/wp-config.php"

# AWS / S3 Offload Media settings (IAM role – no keys needed)
sed -i "/\/\* That's all/i \\
define( 'AS3CF_SETTINGS', serialize( array(\\
    'provider'                 => 'aws',\\
    'use-server-roles'         => true,\\
    'bucket'                   => '$BUCKET',\\
    'region'                   => '$AWS_REGION',\\
    'copy-to-s3'               => true,\\
    'serve-from-s3'            => true,\\
    'remove-local-file'        => false,\\
    'force-https'              => false,\\
    'object-acl'               => 'public-read',\\
) ) );\\
" "$WP_CONFIG"

# ── 10. Install WordPress ────────────────────────────────────
wp core install \
  --path="$WP_DIR" \
  --url="http://$EIP" \
  --title="Cloud WordPress" \
  --admin_user="$WP_ADMIN_USER" \
  --admin_password="$WP_ADMIN_PASS" \
  --admin_email="$WP_ADMIN_EMAIL" \
  --skip-email \
  --allow-root

# ── 11. Install & activate WP Offload Media (Lite) ───────────
wp plugin install amazon-s3-and-cloudfront \
  --activate \
  --path="$WP_DIR" \
  --allow-root

# ── 12. Set correct ownership ────────────────────────────────
chown -R www-data:www-data "$WP_DIR"
find "$WP_DIR" -type d -exec chmod 755 {} \;
find "$WP_DIR" -type f -exec chmod 644 {} \;

# ── 13. Add instructor SSH key ───────────────────────────────
HOME_DIR="/home/ubuntu"
mkdir -p "$HOME_DIR/.ssh"
echo "$INSTRUCTOR_KEY" >> "$HOME_DIR/.ssh/authorized_keys"
chmod 700 "$HOME_DIR/.ssh"
chmod 600 "$HOME_DIR/.ssh/authorized_keys"
chown -R ubuntu:ubuntu "$HOME_DIR/.ssh"

# ── 14. Restart Apache ───────────────────────────────────────
systemctl restart apache2

echo "=== WordPress provisioning complete ==="
