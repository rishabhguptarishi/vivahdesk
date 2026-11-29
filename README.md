# Wedding Manager

Rails 8 app for managing Indian weddings: events, guests and RSVPs.

## Getting started

```sh
docker compose up -d db   # project-local Postgres 17 on localhost:5433
bin/setup --skip-server   # installs gems, prepares the database
bundle exec rspec
bin/dev                   # run the app
```

Development and test read `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_USERNAME`
and `DATABASE_PASSWORD` (defaults match docker-compose.yml). Production reads `DATABASE_URL`.
