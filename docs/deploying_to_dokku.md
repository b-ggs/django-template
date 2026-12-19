# Deploying to Dokku

This guide deploys the app as `django-template` at
`django-template.example.com`. Replace the app name, domain and Dokku host
(`dokku.example.com`) with your own values. The commands assume Dokku 0.31 or
later, which replaced `proxy:ports-set` with `ports:set`.

Before starting, point the domain's `A` record (and `AAAA` record, if used) at
the Dokku host, and make sure ports 80 and 443 on the host are open to the
internet. If you plan to use a Cloudflare Origin CA certificate for HTTPS (see
[Enable HTTPS](#enable-https)), leave the record **Proxied** in Cloudflare and
set the zone's SSL/TLS mode to **Full (strict)**.

## Prepare plugins

Install the official Postgres and Redis service plugins on the Dokku host:

```bash
# On your Dokku host:
sudo dokku plugin:install https://github.com/dokku/dokku-postgres.git --name postgres
sudo dokku plugin:install https://github.com/dokku/dokku-redis.git --name redis
```

The plugin installation commands only need to be run once per Dokku host.

## Create the Dokku app

```bash
# On your Dokku host:
dokku apps:create django-template

# Set the public domain explicitly.
dokku domains:set django-template django-template.example.com
```

## Configure Postgres

Create and link a Postgres service. The image version matches the one in
`compose.yml`, so production runs the same Postgres as development. Linking
the service sets the app's `DATABASE_URL`:

```bash
# On your Dokku host:
dokku postgres:create django-template-postgres \
  --image postgres \
  --image-version 17-trixie
dokku postgres:link django-template-postgres django-template
```

## Configure Redis

Create and link a Redis service, again matching the version in `compose.yml`.
Linking it sets the app's `REDIS_URL`, which configures both the Django cache
and the RQ job queue. Without it, the RQ processes try to connect to
`localhost` and fail.

```bash
# On your Dokku host:
dokku redis:create django-template-redis \
  --image redis \
  --image-version 7.2
dokku redis:link django-template-redis django-template
```

Redis is internal to Dokku and does not need to be exposed publicly.

## Configure environment variables

```bash
# On your Dokku host:

# Generate and set SECRET_KEY.
dokku config:set django-template SECRET_KEY=$(python3 -c "import secrets; print(''.join(secrets.choice([chr(i) for i in range(0x21, 0x7F)]) for i in range(60)));")

dokku config:set django-template \
  ALLOWED_HOSTS=django-template.example.com \
  CSRF_TRUSTED_ORIGINS=https://django-template.example.com

# Optional: enable Sentry reporting.
dokku config:set django-template SENTRY_DSN=https://sentry-dsn-here.com/
```

The Postgres and Redis links manage `DATABASE_URL` and `REDIS_URL`; do not copy
their generated credentials into these commands. `manage.py` and the WSGI
entry point default to `django_template.settings.base`, so
`DJANGO_SETTINGS_MODULE` does not need to be set.

## Configure the Docker build

Configure Dokku to build the Dockerfile's `production` stage:

```bash
# On your Dokku host:
dokku docker-options:add django-template build "--target production"
```

## Configure networking

Forward public HTTP traffic to Gunicorn on the container's port 8000. This
makes the app reachable before a certificate is installed; HTTPS is added in
[Enable HTTPS](#enable-https).

```bash
# On your Dokku host:
dokku ports:set django-template http:80:8000
```

Dokku's nginx accepts request bodies of up to 1 MB by default. If the app
accepts larger uploads, raise the limit to the largest upload plus some room
for the other multipart fields, for example:

```bash
# On your Dokku host:
dokku nginx:set django-template client-max-body-size 25m
dokku proxy:build-config django-template
```

## Deploy the app

```bash
# On your development machine:
git remote add dokku dokku@dokku.example.com:django-template
git push dokku main
```

The `release` process in `Procfile` runs database migrations during each
deployment, and the startup health check in `app.json` waits for `/health/` to
respond before switching traffic to the new release.

## Start the RQ worker and cron scheduler

The repository's `Procfile` defines three long-running process types:

- `web` runs Gunicorn.
- `rq-worker` runs the RQ worker that processes background jobs.
- `rq-cron` runs RQ's cron scheduler, which enqueues the periodic jobs
  registered in `django_template/cron.py`.

Dokku starts one `web` process on the first deployment but does not start the
other process types automatically. Scale each process after the first
successful deployment:

```bash
# On your Dokku host:
dokku ps:scale django-template web=1 rq-worker=1 rq-cron=1
```

Run exactly one `rq-cron` process. Multiple schedulers would enqueue the same
periodic jobs more than once. Additional `rq-worker` processes can be added
later if the queue needs more capacity.

Check the process formation and logs:

```bash
# On your Dokku host:
dokku ps:scale django-template
dokku logs django-template --tail
```

## Enable HTTPS

Use one of the following options. Both end by mapping HTTPS to the container's
port 8000.

### Option A: Cloudflare Origin CA certificate

Cloudflare presents its publicly trusted edge certificate to visitors. A
Cloudflare Origin CA certificate encrypts and authenticates the separate
connection from Cloudflare to Dokku. This avoids ACME challenges, and the
certificate can be issued for up to 15 years.

An Origin CA certificate is trusted by Cloudflare, not by browsers. Keep the
site's DNS record **Proxied** and the Cloudflare SSL/TLS mode on **Full
(strict)**. If proxying is disabled, visitors will receive a certificate
warning.

#### Create a least-privilege Cloudflare API token

In the Cloudflare dashboard, open **My Profile → API Tokens → Create Token**
and create a custom token with this permission:

| Type | Resource             | Permission |
| ---- | -------------------- | ---------- |
| Zone | SSL and Certificates | Edit       |

Under **Zone Resources**, include only the site's zone. Copy the token when
Cloudflare displays it. This token is only needed while issuing or revoking
Origin CA certificates; it is not installed on the app.

#### Generate the private key and CSR

Generate the private key and certificate signing request on the Dokku host so
the private key never leaves the server:

```bash
# On your Dokku host:
umask 077
mkdir -p "$HOME/django-template-origin-ca"
cd "$HOME/django-template-origin-ca"

openssl req \
  -new \
  -newkey rsa:2048 \
  -nodes \
  -keyout origin.key \
  -out origin.csr \
  -subj "/CN=django-template.example.com" \
  -addext "subjectAltName=DNS:django-template.example.com"
```

The certificate covers only `django-template.example.com`. If the app serves
other hostnames, add them to both the CSR's `subjectAltName` extension and the
API request's `hostnames` array.

#### Request the certificate

Use the CSR to request a 5,475-day (15-year) RSA certificate from the
Cloudflare Origin CA API. The token is read without echoing it, so it is not
saved in shell history:

```bash
# On your Dokku host, from $HOME/django-template-origin-ca:
read -rsp "Cloudflare API token: " CLOUDFLARE_API_TOKEN; echo

jq -n \
  --rawfile csr origin.csr \
  '{
    csr: $csr,
    hostnames: ["django-template.example.com"],
    request_type: "origin-rsa",
    requested_validity: 5475
  }' > request.json

curl --fail-with-body --silent --show-error \
  https://api.cloudflare.com/client/v4/certificates \
  --header "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  --header "Content-Type: application/json" \
  --data @request.json \
  > response.json

unset CLOUDFLARE_API_TOKEN

# Fail if Cloudflare returned an API error, then extract the signed certificate.
jq -e '.success == true' response.json >/dev/null
jq -er '.result.certificate' response.json > origin.pem
chmod 0600 origin.key origin.pem
```

Inspect the certificate before installing it:

```bash
openssl x509 -in origin.pem -noout -subject -issuer -dates -ext subjectAltName
```

#### Install the certificate

Stream the certificate and private key to Dokku as a tar archive, then map
HTTPS to the container. The tar transforms give the files the names Dokku
expects without creating extra copies:

```bash
# On your Dokku host, from $HOME/django-template-origin-ca:
tar \
  --transform='s|^origin\.pem$|server.crt|' \
  --transform='s|^origin\.key$|server.key|' \
  -cf - origin.pem origin.key \
  | dokku certs:add django-template

dokku ports:set django-template http:80:8000 https:443:8000
```

Store the certificate's expiry date in your operational reminders. Cloudflare
does not replace a manually installed Origin CA certificate, so it must be
reissued and reinstalled before it expires, or whenever its private key may
have been exposed.

References:

- [Cloudflare Origin CA certificates](https://developers.cloudflare.com/ssl/origin-configuration/origin-ca/)
- [Cloudflare Origin CA create-certificate API](https://developers.cloudflare.com/api/resources/origin_ca_certificates/methods/create/)

#### Accept only Cloudflare traffic and pass visitor IPs

Behind Cloudflare, every request reaches Dokku from a Cloudflare edge server.
By default, Dokku's nginx sets the `X-Forwarded-For` header it sends to the app
to the connecting address, so the app, its logs and Sentry see Cloudflare's IP
rather than the visitor's. Cloudflare sends the visitor's IP in the
`CF-Connecting-IP` header; nginx can pass that on as `X-Forwarded-For`
instead. Only do this once nginx accepts requests from Cloudflare alone:
otherwise anyone who connects to the Dokku host directly can send the header
and pick the IP the app sees.

First, build an nginx allow list from
[Cloudflare's IP ranges](https://www.cloudflare.com/ips/) and inspect it:

```bash
# On your Dokku host:
{
  curl -fsS https://www.cloudflare.com/ips-v4/; echo
  curl -fsS https://www.cloudflare.com/ips-v6/; echo
} | grep -E '^[0-9a-fA-F.:]+/[0-9]+$' | sed 's/.*/allow &;/' > cloudflare.conf
echo 'deny all;' >> cloudflare.conf
cat cloudflare.conf
```

The file must contain an `allow` line for every range, followed by
`deny all;`. If either download failed, the file holds only `deny all;`, which
would block all traffic; rerun the command instead of installing it.

Install the file in the app's `nginx.conf.d` directory, which Dokku includes in
the app's nginx server blocks. Then pass `CF-Connecting-IP` as
`X-Forwarded-For` and rebuild the nginx configuration:

```bash
# On your Dokku host:
sudo install -d -o dokku -g dokku /home/dokku/django-template/nginx.conf.d
sudo install -o dokku -g dokku -m 0644 cloudflare.conf \
  /home/dokku/django-template/nginx.conf.d/cloudflare.conf
rm cloudflare.conf

dokku nginx:set django-template x-forwarded-for-value '$http_cf_connecting_ip'
dokku proxy:build-config django-template
```

`X-Forwarded-Proto` needs no change: under **Full (strict)**, Cloudflare
connects to the origin over HTTPS, so nginx's default value is already
`https`.

Requests sent to the Dokku host directly now receive `403 Forbidden`, while
requests through Cloudflare still work. Cloudflare changes its IP ranges
rarely, but when it does, regenerate and reinstall `cloudflare.conf`.

References:

- [Dokku: running behind another proxy](https://dokku.com/docs/networking/proxies/nginx/#running-behind-another-proxy--configuring-x-forwarded--headers)
- [Cloudflare: restoring original visitor IPs](https://developers.cloudflare.com/support/troubleshooting/restoring-visitor-ips/restoring-original-visitor-ips/)

### Option B: Your own certificate

If you already have a certificate and key for the domain, put them in a tar
archive as `server.crt` and `server.key`, then install it and map HTTPS:

```bash
# On your Dokku host:
dokku certs:add django-template < /path/to/certs/django-template.example.com.tar
dokku ports:set django-template http:80:8000 https:443:8000
```

### Verify HTTPS

```bash
# On your Dokku host:
dokku certs:report django-template
dokku ports:report django-template
curl --head https://django-template.example.com
```

The `curl` request should return a normal HTTP response without a certificate
error. With an Origin CA certificate, the request goes through Cloudflare; a
direct TLS request to the Dokku host will not be browser-trusted, because that
certificate is only for Cloudflare-to-origin traffic.

If the app's domains change, update `ALLOWED_HOSTS`, `CSRF_TRUSTED_ORIGINS` and
`dokku domains:set`, and issue a new certificate covering the complete hostname
list.
