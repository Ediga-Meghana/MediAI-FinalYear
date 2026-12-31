# MediAI security and document operations

## Before deployment

Flyway V11 adds a storage version and a durable cleanup queue. Starting the
backend with automatic Flyway migrations enabled will apply it to the selected
database. Review the target, backup and migration approval before starting it.
An isolated H2 run does not validate MySQL deployment.

Set MEDIAI_DOCUMENT_KEY in the backend process environment through a protected
secret store. Use standard Base64 encoding of 32 cryptographically random bytes.
Use a separate key per environment, independent of JWT and database credentials.
Keep a protected recovery copy separate from database and file backups. Never
put the key in a repository file, log, shell command line, Flutter build or APK.
Without a valid key, uploads and encrypted reads return HTTP 503. A different
valid key cannot decrypt earlier uploads. Do not rotate the key in place without
a separately reviewed re-encryption and recovery plan.

Keep the document directory private to the backend account. The default is
the existing .mediai/sprint_documents directory under the service user's home.
The mediai.documents.root setting selects another directory. Pair each database
with its own directory. All instances using the same database must see the same
files and key. Restrict filesystem, database, backup and administrator access.

## Storage and removal

New uploads use storage version 1. Each file contains a random 12-byte nonce
followed by AES-256-GCM ciphertext and a 16-byte authentication tag. The
authenticated context includes the owner ID, document ID, MIME type and version.
Version 0 preserves the previous file format. No automatic conversion occurs.
Original filenames, MIME types and other database metadata remain readable in
the database. Protect these and legacy files with storage and backup encryption.

A successful deletion removes the listing and commits a cleanup job in the
same database transaction. A worker runs once per minute while the backend is
running and processes at most 100 jobs per pass. Missing files count as removed.
Failed jobs remain queued. Monitor the pending count, oldest request and
attempts without exporting document IDs. Investigate persistent failures by
checking the configured volume, service account permissions and file locks.
Keep the queue intact so cleanup can retry. Backups follow their own retention
policy. A crash during upload may leave an unlisted encrypted file. Reconcile
such files only through a separately authorized maintenance process.

## Abuse controls and privacy

One-minute request windows are local to one process. Login allows 10 attempts
per normalized email and 60 per direct client address. Invitation creation
allows 5 per patient and claiming allows 10 per caregiver. HTTP 429 includes
Retry-After in seconds. Rejected requests do not extend the window. Deployments
behind proxies or with multiple replicas need coordinated upstream limits.

Keep request-body tracing, SQL parameter tracing and authorization header
logging disabled. Reverse proxies, database servers, Ollama, third-party
plugins and device clipboard managers have independent logging and retention
settings. Check these separately with synthetic accounts only.
