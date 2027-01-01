#!/bin/bash
set -e

# Wait for OpenLDAP to be available
echo "Waiting for OpenLDAP to be available..."
until nc -z openldap 1389; do
    echo "OpenLDAP not ready, retrying in 5 seconds..."
    sleep 5
done
echo "OpenLDAP is ready!"

# Ensure /app/.env exists with restricted permissions before writing secrets
touch /app/.env || { echo "Error: Cannot create .env file"; exit 1; }
chown www-data:www-data /app/.env || echo "Warning: Failed to change ownership of .env"
chmod 640 /app/.env || echo "Warning: Failed to change permissions of .env"

# Check if APP_KEY is set and valid, otherwise generate a new one
if [ -z "$APP_KEY" ] || [ "$APP_KEY" = "base64:SomeRandomString" ]; then
    echo "Generating new APP_KEY..."
    APP_KEY=$(php artisan key:generate --show)

    # Remove all existing APP_KEY lines, then add the new one
    sed -i '/^APP_KEY=/d' /app/.env
    # (sed's "1i" writes nothing to an empty file, so append instead)
    echo "APP_KEY=$APP_KEY" >> /app/.env

    export APP_KEY
else
    echo "Using provided APP_KEY"
fi

# Escape \, ", $, and ` so dotenv double-quoted values preserve special characters
escape_dotenv_value() {
    local val=$1
    val=${val//\\/\\\\}
    val=${val//\"/\\\"}
    val=${val//\$/\\\$}
    val=${val//\`/\\\`}
    printf '%s' "$val"
}

ESCAPED_LDAP_PASSWORD=$(escape_dotenv_value "$LDAP_PASSWORD")

# Remove existing APP_DEBUG and LDAP_ lines to avoid duplicates, then write current config
sed -i '/^APP_DEBUG=/d;/^LDAP_/d' /app/.env

cat <<EOL >> /app/.env
APP_DEBUG=false
LDAP_CONNECTION=ldap
LDAP_HOST=openldap
LDAP_USERNAME=cn=admin,dc=example,dc=org
LDAP_PASSWORD="$ESCAPED_LDAP_PASSWORD"
LDAP_PORT=1389
LDAP_SSL=false
LDAP_TLS=false
LDAP_NAME="LDAP Server"
EOL


# Try to set permissions on Laravel storage directories
echo "Setting permissions on storage directories..."
chown -R www-data:www-data /app/storage || echo "Warning: Failed to change ownership of /app/storage. Continuing..."
chmod -R 775 /app/storage || echo "Warning: Failed to change permissions of /app/storage. Continuing..."

# Clear Laravel caches
php artisan config:clear
php artisan cache:clear
php artisan config:cache

# Start the phpLDAPadmin application
exec php artisan serve --host=0.0.0.0 --port=8080