#!/bin/bash
# cloud-init: drop install script + register systemd service
# Actual WordPress installation runs via systemd after network is ready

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

# ── Write the actual install script to /opt/ ─────────────────
cat > /opt/wordpress-install.sh <<SCRIPT
#!/bin/bash
set -euxo pipefail
exec > /var/log/wordpress-install.log 2>&1

DB_HOST="$DB_HOST"
DB_NAME="$DB_NAME"
DB_USER="$DB_USER"
DB_PASS="$DB_PASS"
BUCKET="$BUCKET"
AWS_REGION="$AWS_REGION"
WP_ADMIN_USER="$WP_ADMIN_USER"
WP_ADMIN_PASS="$WP_ADMIN_PASS"
WP_ADMIN_EMAIL="$WP_ADMIN_EMAIL"
EIP="$EIP"
INSTRUCTOR_KEY="$INSTRUCTOR_KEY"
WP_DIR="/var/www/html"
PHP_VERSION="8.3"
MARIADB_VERSION="11.8"

# ── 0. Netplan route for DB subnet via enX1 ──────────────────
cat > /etc/netplan/60-route-db.yaml <<EOF
network:
  version: 2
  ethernets:
    enX1:
      dhcp4: true
      dhcp4-overrides:
        use-routes: false
      routes:
        - to: 172.16.1.0/24
          via: 172.16.1.1
          table: 1001
      routing-policy:
        - from: 172.16.1.0/24
          table: 1001
EOF
chmod 600 /etc/netplan/60-route-db.yaml
netplan apply

# ── 1. System update ─────────────────────────────────────────
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y

# ── 2. MariaDB client (pinned 11.8) ──────────────────────────
curl -fsSL https://downloads.mariadb.com/MariaDB/mariadb_repo_setup \
  | bash -s -- --mariadb-server-version="mariadb-\$MARIADB_VERSION"
apt-get install -y mariadb-client

# ── 3. Apache2 ───────────────────────────────────────────────
apt-get install -y apache2
a2enmod rewrite

# ── 4. PHP 8.3 ───────────────────────────────────────────────
apt-get install -y \
  php\$PHP_VERSION \
  php\$PHP_VERSION-mysql \
  php\$PHP_VERSION-curl \
  php\$PHP_VERSION-gd \
  php\$PHP_VERSION-mbstring \
  php\$PHP_VERSION-xml \
  php\$PHP_VERSION-xmlrpc \
  php\$PHP_VERSION-soap \
  php\$PHP_VERSION-intl \
  php\$PHP_VERSION-zip \
  php\$PHP_VERSION-imagick \
  libapache2-mod-php\$PHP_VERSION

php -v | grep "PHP \$PHP_VERSION"

# ── 5. PHP tuning ────────────────────────────────────────────
PHP_INI="/etc/php/\$PHP_VERSION/apache2/php.ini"
sed -i 's/^upload_max_filesize.*/upload_max_filesize = 64M/' "\$PHP_INI"
sed -i 's/^post_max_size.*/post_max_size = 64M/'             "\$PHP_INI"
sed -i 's/^memory_limit.*/memory_limit = 256M/'              "\$PHP_INI"
sed -i 's/^max_execution_time.*/max_execution_time = 300/'   "\$PHP_INI"

# ── 6. Apache VHost ──────────────────────────────────────────
cat > /etc/apache2/sites-available/wordpress.conf <<'APACHECONF'
<VirtualHost *:80>
    DocumentRoot /var/www/html
    <Directory /var/www/html>
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog  $${APACHE_LOG_DIR}/error.log
    CustomLog $${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
APACHECONF

a2dissite 000-default.conf
a2ensite wordpress.conf
systemctl enable apache2

# ── 7. WP-CLI ────────────────────────────────────────────────
curl -fsSL https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
  -o /usr/local/bin/wp
chmod +x /usr/local/bin/wp

# ── 8. Download WordPress ────────────────────────────────────
rm -rf "\$WP_DIR"/*
wp core download --path="\$WP_DIR" --allow-root

# ── 9. wp-config.php ─────────────────────────────────────────
# Wait for RDS to accept connections
echo "Waiting for RDS..."
until mysql -h "\$DB_HOST" -u "\$DB_USER" -p"\$DB_PASS" -e "SELECT 1;" 2>/dev/null; do
  echo "RDS not ready, retrying in 10s..."
  sleep 10
done
echo "RDS ready!"

wp config create \
  --path="\$WP_DIR" \
  --dbname="\$DB_NAME" \
  --dbuser="\$DB_USER" \
  --dbpass="\$DB_PASS" \
  --dbhost="\$DB_HOST" \
  --allow-root

WP_CONFIG="\$WP_DIR/wp-config.php"
sed -i "/\/\* That's all/i define( 'AS3CF_SETTINGS', serialize( array( 'provider' => 'aws', 'use-server-roles' => true, 'bucket' => '\$BUCKET', 'region' => '\$AWS_REGION', 'copy-to-s3' => true, 'serve-from-s3' => true, 'remove-local-file' => false, 'force-https' => false, 'object-acl' => 'public-read' ) ) );" "\$WP_CONFIG"

# ── 10. Install WordPress ────────────────────────────────────
wp core install \
  --path="\$WP_DIR" \
  --url="http://\$EIP" \
  --title="Cloud WordPress" \
  --admin_user="\$WP_ADMIN_USER" \
  --admin_password="\$WP_ADMIN_PASS" \
  --admin_email="\$WP_ADMIN_EMAIL" \
  --skip-email \
  --allow-root

# ── 11. WP Offload Media plugin ──────────────────────────────
wp plugin install amazon-s3-and-cloudfront \
  --activate \
  --path="\$WP_DIR" \
  --allow-root

# ── 12. Permissions ──────────────────────────────────────────
chown -R www-data:www-data "\$WP_DIR"
find "\$WP_DIR" -type d -exec chmod 755 {} \;
find "\$WP_DIR" -type f -exec chmod 644 {} \;

# ── 13. Instructor SSH key ────────────────────────────────────
HOME_DIR="/home/ubuntu"
mkdir -p "\$HOME_DIR/.ssh"
echo "\$INSTRUCTOR_KEY" >> "\$HOME_DIR/.ssh/authorized_keys"
chmod 700 "\$HOME_DIR/.ssh"
chmod 600 "\$HOME_DIR/.ssh/authorized_keys"
chown -R ubuntu:ubuntu "\$HOME_DIR/.ssh"

# ── 14. Restart Apache ───────────────────────────────────────
systemctl restart apache2

echo "=== WordPress provisioning complete ==="
SCRIPT

chmod +x /opt/wordpress-install.sh

# ── Write systemd service ─────────────────────────────────────
cat > /etc/systemd/system/wordpress-install.service <<'UNIT'
[Unit]
Description=WordPress Installation
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/log/wordpress-install.log

[Service]
Type=oneshot
ExecStart=/opt/wordpress-install.sh
RemainAfterExit=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable wordpress-install.service
systemctl start wordpress-install.service
