from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    # These names must match your .env variables exactly
    FRONTEND_URL: str = "http://localhost:3000"
    SUPABASE_SERVICE_KEY: str
    SUPABASE_URL: str

    # This automatically loads from .env if running locally
    model_config = {"env_file": ".env"}


# Create a singleton instance
settings = Settings()
