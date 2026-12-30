# Alwaysdata personal beta

Alwaysdata Free is for personal, non-profit use. Check the current plan terms before monetizing. The free account has limited resources. Use a paid host for a commercial launch.

## Set up

1. Create a PostgreSQL database in Databases → PostgreSQL and grant the app user access.
2. From the repository root run `bash scripts/deploy-alwaysdata.sh ACCOUNT SHA256:FINGERPRINT` using the SSH host fingerprint shown in Remote access → SSH/SFTP. Enter your existing SSH password only in your terminal. The script verifies the host key and uploads only the API files, then creates a virtualenv and installs dependencies. It stops if the destination directory already exists.
3. Under Web → Sites, configure a Python WSGI site. Set the application path to `mexico-app/alwaysdata_wsgi.py`, working directory to `mexico-app`, and virtualenv directory to `mexico-app/.venv`. Match the Python version used by the virtualenv.
4. In the site's environment variables, enter the following values using your database details. Enter the password directly in the dashboard. Never commit or share it.

~~~text
MEXICO_DB_HOST=postgresql-ACCOUNT.alwaysdata.net
MEXICO_DB_NAME=ACCOUNT_community
MEXICO_DB_USER=ACCOUNT
MEXICO_DB_PASSWORD=YOUR_DATABASE_PASSWORD
~~~

The WSGI launcher uses TLS with certificate verification. If the database server does not support verified TLS, check with Alwaysdata support before changing the connection configuration. Alternatively, set a complete `DATABASE_URL` using your provider's verified TLS settings.

5. Enable HTTPS and force HTTPS in the site's SSL settings. Check `https://YOUR-SITE/health` for `{"ok": true}`. Check site logs if startup fails.
6. In a Debug iOS build open Perfil → Cuenta comunitaria → Configurar servidor. Enter the HTTPS site origin and tap Guardar y conectar. For Release set `MEXICO_API_BASE_URL` in Xcode build settings.

The entry point initializes the schema at startup. Configure SMTP separately for password recovery. Before inviting real users, verify moderation, account deletion, backups and recovery.

## Later move to Render

Deploy the same backend Docker image on Render with a managed PostgreSQL database and set `DATABASE_URL` as a secret environment variable. Use PostgreSQL's native dump and restore tools to migrate during a write freeze. Verify accounts, posts and images before switching the iOS endpoint. Keep a protected backup.
