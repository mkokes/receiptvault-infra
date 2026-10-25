#!/usr/bin/env bash
# Builds receiptvault-web with production config, uploads it to the app bucket,
# and invalidates CloudFront. Hashed assets are cached for a year; the HTML,
# service worker, and manifest are always revalidated so updates show up.
source "$(dirname "$0")/lib.sh"
require_dir "$WEB_DIR"

"$(dirname "$0")/write-web-env.sh"

echo "==> Building web app"
(cd "$WEB_DIR" && npm ci && npm run build)

bucket="$(tf_output app_bucket)"
distribution="$(tf_output distribution_id)"
dist="$WEB_DIR/dist"

echo "==> Uploading to s3://$bucket"
aws s3 sync "$dist" "s3://$bucket" --delete \
  --exclude "index.html" --exclude "sw.js" --exclude "*.webmanifest" --exclude "registerSW.js" \
  --cache-control "public, max-age=31536000, immutable"

for f in index.html sw.js registerSW.js manifest.webmanifest; do
  [[ -f "$dist/$f" ]] || continue
  aws s3 cp "$dist/$f" "s3://$bucket/$f" --cache-control "no-cache"
done

echo "==> Invalidating CloudFront"
aws cloudfront create-invalidation --distribution-id "$distribution" --paths "/*" \
  --query "Invalidation.Id" --output text

echo "Deployed $(tf_output app_url)"
