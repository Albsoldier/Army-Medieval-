# Production PUBLIC keys that verify signed update manifests (RSA, PEM):
#   manifest_public.pem       the current release key
#   manifest_public_next.pem  optional: the next key, during a rotation
# Install them with tools/release/release.mjs install-public-key; see
# LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md. A release launcher with no key here
# refuses every update. PRIVATE keys never go here, or anywhere in the repository.
