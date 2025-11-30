from fastapi import APIRouter, HTTPException
from models import ApiKeyUpdateRequest, UserResponse, CoverLetterTemplateRequest
from services.supabase_client import supabase_client

router = APIRouter(prefix="/api/user", tags=["user"])


@router.post("/api-keys")
async def update_api_keys(request: ApiKeyUpdateRequest):
    """Update user's API keys"""
    try:
        update_data = {}

        if request.api_key_google is not None:
            update_data["api_key_google"] = request.api_key_google
        if request.api_key_claude is not None:
            update_data["api_key_claude"] = request.api_key_claude
        if request.api_key_openai is not None:
            update_data["api_key_openai"] = request.api_key_openai
        if request.api_key_ollama is not None:
            update_data["api_key_ollama"] = request.api_key_ollama

        if not update_data:
            raise HTTPException(status_code=400, detail="No API keys provided")

        response = (
            supabase_client.table("user")
            .update(update_data)
            .eq("user_name", request.user_name)
            .execute()
        )

        return {"message": "API keys updated successfully"}

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error updating API keys: {str(e)}"
        )


@router.get("/{user_name}", response_model=UserResponse)
async def get_user(user_name: str):
    """Get user information"""
    try:
        response = (
            supabase_client.table("user")
            .select("*")
            .eq("user_name", user_name)
            .single()
            .execute()
        )
        if not response.data:
            raise HTTPException(status_code=404, detail="User not found")

        user_data = response.data

        print("Fetched user data:", user_data)

        return UserResponse(
            user_name=user_data["user_name"],
            user_email=user_data["user_email"],
            name=user_data["name"],
            has_google_key=bool(user_data.get("api_key_google")),
            has_claude_key=bool(user_data.get("api_key_claude")),
            has_openai_key=bool(user_data.get("api_key_openai")),
            has_ollama_key=bool(user_data.get("api_key_ollama")),
            cover_letter_template=user_data.get("cover_letter_template"),

        )

    except Exception as e:
        print(f"Error fetching user: {str(e)}")
        raise HTTPException(status_code=404, detail="User not found")


@router.post("/cover-letter-template")
async def update_cover_letter_template(request: CoverLetterTemplateRequest):
    """Update user's cover letter template"""
    try:
        response = (
            supabase_client.table("user")
            .update({"cover_letter_template": request.cover_letter_template})
            .eq("user_name", request.user_name)
            .execute()
        )

        return {"message": "Cover letter template updated successfully"}

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error updating cover letter template: {str(e)}"
        )


@router.delete("/cover-letter-template")
async def delete_cover_letter_template(user_name: str):
    """Delete user's cover letter template"""
    try:
        response = (
            supabase_client.table("user")
            .update({"cover_letter_template": None})
            .eq("user_name", user_name)
            .execute()
        )

        return {"message": "Cover letter template deleted successfully"}

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error deleting cover letter template: {str(e)}"
        )


@router.delete("/api-keys")
async def remove_api_key(user_name: str, provider: str):
    """Remove a specific API key for a user"""
    try:
        if provider not in ["google", "claude", "openai", "ollama"]:
            raise HTTPException(
                status_code=400,
                detail="Invalid provider. Must be 'google', 'claude', 'openai', or 'ollama'",
            )

        # Map provider to column name
        column_map = {
            "google": "api_key_google",
            "claude": "api_key_claude",
            "openai": "api_key_openai",
            "ollama": "api_key_ollama",
        }

        update_data = {column_map[provider]: None}

        response = (
            supabase_client.table("user")
            .update(update_data)
            .eq("user_name", user_name)
            .execute()
        )

        return {"message": f"{provider.capitalize()} API key removed successfully"}

    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error removing API key: {str(e)}")


@router.post("/create")
async def create_user(user_name: str, user_email: str, name: str):
    """Create a new user or return existing user"""
    try:
        # First check if user already exists
        existing = (
            supabase_client.table("user")
            .select("user_name")
            .eq("user_name", user_name)
            .execute()
        )

        if existing.data and len(existing.data) > 0:
            # User already exists, return success
            return {"message": "User already exists", "user_name": user_name}

        # Create new user
        response = (
            supabase_client.table("user")
            .insert({"user_name": user_name, "user_email": user_email, "name": name})
            .execute()
        )

        return {"message": "User created successfully", "user_name": user_name}

    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error creating user: {str(e)}")
