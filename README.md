# Workout API - Backend

A Rails API application for managing workout data.

## Setup

1. Install dependencies:
```bash
cd workout-api
bundle install
```

2. Create `.env` file:
```bash
# Create .env file from example
cat > .env << 'EOF'
# Database Configuration
DATABASE_USERNAME=postgres
DATABASE_PASSWORD=password
DATABASE_HOST=localhost
DATABASE_PORT=5435

# Rails Secret Key Base (generate with: rails secret)
SECRET_KEY_BASE=your_secret_key_base_here

# Google OAuth Configuration (must match frontend!)
GOOGLE_CLIENT_ID=your_google_client_id_here

# Frontend URL (for CORS)
FRONTEND_URL=http://localhost:3000
EOF
```

**Important:** Replace `your_secret_key_base_here` and `your_google_client_id_here` with your actual values!

3. Generate a secret key (if needed):
```bash
rails secret
# Copy the output and paste it as SECRET_KEY_BASE in .env
```

4. Setup database:
```bash
rails db:create
rails db:migrate
```

5. Run the server:
```bash
rails server
# or
rails s
# Server will start on http://localhost:3001
```

## PDF Table Extraction Dependencies

The PDF parser now prefers using [Camelot](https://camelot-py.readthedocs.io/) for table-aware extraction. Install the Python dependencies on the host running the Rails app:

```bash
pip install camelot-py==1.0.9 numpy<2 opencv-python-headless==4.10.0.84
```

Camelot uses `pypdfium2` internally, so no Ghostscript installation is required. If Camelot fails or is unavailable, the service will automatically fall back to the legacy text-based parser.

## Environment Variables

- `DATABASE_USERNAME` - PostgreSQL username (default: postgres)
- `DATABASE_PASSWORD` - PostgreSQL password (default: password)
- `DATABASE_HOST` - PostgreSQL host (default: localhost)
- `DATABASE_PORT` - PostgreSQL port (default: 5435)
- `SECRET_KEY_BASE` - Rails secret key base (generate with `rails secret`)
- `GOOGLE_CLIENT_ID` - Google OAuth Client ID (must match frontend `.env.local`)
- `FRONTEND_URL` - Frontend application URL (default: http://localhost:3000)

## Troubleshooting

### Backend not responding
- Make sure the server is running: `rails s`
- Check if port 3001 is available
- Verify `.env` file exists and has correct values

### Authentication fails (401)
- Verify `GOOGLE_CLIENT_ID` matches between frontend and backend
- Check backend logs for error messages
- Ensure database is set up: `rails db:create db:migrate`
