# Oracle Free Tier and a future move to Render

## Architecture

The Oracle VM runs the existing API with SQLite in a persistent Docker volume. Caddy provides HTTPS. PostgreSQL is supported through DATABASE_URL for a future Render deployment. The API contract remains unchanged. This repository does not provision cloud resources or create a domain.

## Oracle setup

1. Create an Oracle Cloud account and an Always Free eligible Linux VM in your home region. Check the console for current eligibility and availability before creating resources. Avoid paid shapes and services. Free capacity may be unavailable.
2. Install Docker Engine and the Docker Compose plugin using the official instructions for your VM operating system. Configure SSH access securely.
3. Assign a public IP and point a DNS A record such as api.example.com to it. In OCI network security rules and the VM firewall, allow TCP 80 and 443. Restrict SSH (22) to your own IP. Do not expose port 8080.
4. Clone this repository and check out the deployment branch. From the repository root run

~~~sh
cp deploy/oracle/.env.example deploy/oracle/.env
~~~

Edit deploy/oracle/.env and replace DOMAIN with your real hostname. Then run

~~~sh
docker compose --env-file deploy/oracle/.env -f deploy/oracle/compose.yaml up -d --build
docker compose --env-file deploy/oracle/.env -f deploy/oracle/compose.yaml ps
curl https://api.example.com/health
~~~

Caddy obtains a certificate when DNS and inbound ports are ready. Replace the example hostname in the health check. Inspect logs with docker compose using the same arguments and the logs command. The API is reachable only through the proxy.

In the iOS Debug build open Perfil → Cuenta comunitaria → Configurar servidor, enter the HTTPS origin, then Guardar y conectar. For a release, set MEXICO_API_BASE_URL in Xcode build settings. Never commit secrets or signing credentials.

## Operations

Keep the SQLite volume across redeployments. Schedule encrypted off-VM SQLite backups using SQLite's backup API or CLI .backup, including a tested restore procedure. Do not copy just the main file while WAL is active. Backups contain private accounts and images. Monitor disk usage, health and Oracle billing. Configure SMTP environment variables before enabling password recovery. Human moderation and operational support are needed before inviting public users. See production-readiness.md.

## Move to Render

Use a paid persistent PostgreSQL instance and a Docker web service with backend/Dockerfile and repository root as the build context. Set DATABASE_URL to the internal PostgreSQL connection URL in Render's secret environment settings. The Docker startup initializes the schema. Do not enable multiple independent SQLite replicas. Do not set MEXICO_TRUST_PROXY unless the API is isolated behind a trusted proxy that sanitizes forwarded headers.

For existing data, schedule downtime and stop writes on Oracle. Make a consistent SQLite backup using the SQLite backup API. Securely transfer the backup to a trusted machine with this code and dependencies. Initialize the empty Render database and run

~~~sh
python -m backend.migrate_sqlite /secure/path/community-backup.sqlite3 --confirm-empty-target
~~~

Set DATABASE_URL securely in that process environment. The command refuses a nonempty destination. It copies accounts, posts, images and social data in a transaction. Sessions, password reset tokens and rate-limit counters are intentionally omitted. Users sign in again. Validate counts and sample images before switching the iOS API URL. Keep the old service stopped or read-only until verification, and retain a protected rollback backup.

For larger scale, move images to object storage and add a migration plan before increasing traffic. The current schema stores images in the database.
