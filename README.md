# ThePrompter

A Rails application that aggregates movie and TV show data from IMDb, TMDB, and Plex to help you discover what to watch next.

## Prerequisites

- Docker and Docker Compose
- PostgreSQL 16+ (running externally)
- Redis 7+ (running externally)

## Local Development Setup

### 1. Configure Environment

```bash
cp .env.example .env
```

Edit `.env` and set your values:

```env
# Required
DB_HOST=your-postgres-host
DB_USER=prompter
DB_PASSWORD=your-password
REDIS_URL=redis://host:6379/1
TMDB_API_KEY=your_tmdb_api_key

# Plex (at least one method)
PLEX_URL=http://your-plex-server:32400
PLEX_TOKEN=your_plex_token
```

### 2. Build Docker Images

```bash
docker-compose build
```

### 3. Setup Database

```bash
docker-compose run --rm web bin/rails db:create db:migrate
```

### 4. Start Services

```bash
docker-compose up
```

This starts:
- **web** on http://localhost:3000
- **sidekiq** for background jobs

### 5. Trigger Data Import

```bash
docker-compose exec web bin/rails runner "ImportOrchestratorJob.perform_async"
```

Monitor progress:

```bash
docker-compose logs -f sidekiq
```

## Production Setup

Docker images are automatically built and published to GitHub Container Registry on every push to `main`.

### 1. Create Production Docker Compose

Create `docker-compose.prod.yml`:

```yaml
services:
  web:
    image: ghcr.io/riccardo-casazza/theprompter:main
    command: bundle exec rails server -b 0.0.0.0
    ports:
      - "3000:3000"
    env_file:
      - .env.production
    environment:
      RAILS_ENV: production
    restart: unless-stopped

  sidekiq:
    image: ghcr.io/riccardo-casazza/theprompter:main
    command: bundle exec sidekiq
    env_file:
      - .env.production
    environment:
      RAILS_ENV: production
      BACKUP_DIR: /backups
    volumes:
      - ./backups:/backups
    restart: unless-stopped
```

### 2. Configure Production Environment

Create `.env.production`:

```env
# Database
DB_HOST=your-postgres-host
DB_USER=prompter
DB_PASSWORD=your-secure-password
DB_NAME=prompter_production

# Redis
REDIS_URL=redis://your-redis-host:6379/1

# TMDB API
TMDB_API_KEY=your_tmdb_api_key

# Plex
PLEX_URL=http://your-plex-server:32400
PLEX_TOKEN=your_plex_token

# Rails
SECRET_KEY_BASE=generate-with-rails-secret
RAILS_LOG_TO_STDOUT=true
```

Generate a secret key:

```bash
docker-compose run --rm web bin/rails secret
```

### 3. Deploy

```bash
# Pull the latest image
docker-compose -f docker-compose.prod.yml pull

# Run migrations
docker-compose -f docker-compose.prod.yml run --rm web bin/rails db:migrate

# Start services
docker-compose -f docker-compose.prod.yml up -d
```

### 4. Initial Data Import

```bash
docker-compose -f docker-compose.prod.yml exec web bin/rails runner "ImportOrchestratorJob.perform_async"
```

### 5. Verify Services

```bash
# Check containers are running
docker-compose -f docker-compose.prod.yml ps

# Check logs
docker-compose -f docker-compose.prod.yml logs -f
```

### Maintenance

```bash
# View Sidekiq logs
docker-compose -f docker-compose.prod.yml logs -f sidekiq

# Restart services
docker-compose -f docker-compose.prod.yml restart

# Stop services
docker-compose -f docker-compose.prod.yml down

# Update and redeploy
docker-compose -f docker-compose.prod.yml pull
docker-compose -f docker-compose.prod.yml up -d
```

## My Ratings, Favourites and Blacklist

Ratings are stored in ThePrompter itself. Rate titles from any list, or from the **My Ratings** page, where you can also load an IMDb ratings export and download all your ratings as CSV. Favourite actors, directors, writers and composers are managed on the **My Favourites** page, which looks people up on TMDB.

Hide titles you never want to see again with the **Hide** button of any title list, and manage them on the **My Blacklist** page.

`PersonalDataBackupJob` saves your ratings, favourites and blacklist every night to `BACKUP_DIR`, keeping the last 60 files of each. Any of these files can be loaded back from the My Ratings, My Favourites and My Blacklist pages. In production, mount that directory as a volume (see above), or the backups disappear with the container.

## MCP Server

The web app exposes its data to AI assistants at `/mcp` ([Model Context Protocol](https://modelcontextprotocol.io), Streamable HTTP). To connect Claude Code, replacing the host with the machine running the app:

```bash
claude mcp add --transport http theprompter http://localhost:3000/mcp
```

| Tool | Purpose |
|------|---------|
| `search_titles` | Search by rating, year, genre, runtime, language, awards, person, Plex status... |
| `find_title` | Find a title by its original name |
| `get_title` | All details about one title |
| `get_taste_profile` | What you like, based on your ratings and favorite people |
| `data_status` | How recent and complete the data is |

All tools are read-only, and their queries run in read-only database transactions. There is no authentication: anyone on your network can query your ratings and Plex library. Don't expose the app to the internet as is.

## Useful Commands

```bash
# View logs
docker-compose logs -f web
docker-compose logs -f sidekiq

# Run a one-off Ruby command
docker-compose exec web bin/rails runner "puts TitleBasic.count"

# Run tests
docker-compose exec web bin/rspec

# Stop services
docker-compose down
```
