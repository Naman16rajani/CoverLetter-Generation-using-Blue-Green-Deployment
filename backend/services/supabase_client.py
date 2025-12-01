from supabase import create_client, Client
from config import settings



class SupabaseService:
    """Singleton service for Supabase client"""

    _instance: Client = None

    @classmethod
    def get_client(cls) -> Client:
        """Get or create Supabase client instance"""
        if cls._instance is None:
            url = settings.SUPABASE_URL
            service_key = settings.SUPABASE_SERVICE_KEY

            if not url or not service_key:
                raise ValueError(
                    "SUPABASE_URL and SUPABASE_SERVICE_KEY must be set in environment"
                )

            cls._instance = create_client(url, service_key)

        return cls._instance


# Export singleton instance
supabase_client = SupabaseService.get_client()
