# Render deployment configuration

This release includes the PostgreSQL connection string supplied for the `roblox` database in `config.json`.

1. Replace the repository's entire `config.json` with this release's `config.json`.
2. Commit and push the change.
3. In Render, choose **Manual Deploy → Deploy latest commit**.
4. Check the Render logs for successful startup and database connectivity.

Keep `config.json` private: it contains the database password, admin credentials, and session secret. Because the database password was shared in a chat, rotate it in your database provider after deployment and update `database.url` with the new connection string. Do not commit this file to a public repository.
