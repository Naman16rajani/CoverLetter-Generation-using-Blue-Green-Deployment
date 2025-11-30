from fastapi import APIRouter, HTTPException
from models import ResumeUploadRequest, ResumeUploadResponse
from services.supabase_client import supabase_client
from services.pdf_extractor import extract_text_from_pdf
from services.docx_extractor import extract_text_from_docx
import base64
import uuid
from datetime import datetime

router = APIRouter(prefix="/api/resume", tags=["resume"])


@router.post("/upload", response_model=ResumeUploadResponse)
async def upload_resume(request: ResumeUploadRequest):
    """
    Upload and process a resume file

    1. Decode base64 file content
    2. Extract text from PDF or DOCX
    3. Save to Supabase storage
    4. Store metadata and text in database
    """
    try:
        # Decode base64 file content
        file_content = base64.b64decode(request.file_content)

        # Determine file type and extract text
        file_extension = request.file_name.lower().split(sep=".")[-1]

        if file_extension == "pdf":
            resume_text = extract_text_from_pdf(file_content)
        elif file_extension in ["docx", "doc"]:
            resume_text = extract_text_from_docx(file_content)
        else:
            raise HTTPException(
                status_code=400,
                detail="Unsupported file format. Please upload PDF or DOCX.",
            )

        # Generate unique resume ID
        resume_id = str(uuid.uuid4())

        # Save file to Supabase storage
        storage_path = f"{request.user_name}/{resume_id}/{request.file_name}"

        storage_response = supabase_client.storage.from_("resumes").upload(
            path=storage_path,
            file=file_content,
            file_options={"content-type": f"application/{file_extension}"},
        )

        # Prepare metadata
        resume_metadata = {
            "file_name": request.file_name,
            "file_size": len(file_content),
            "file_type": file_extension,
            "uploaded_at": datetime.utcnow().isoformat(),
        }

        # Insert into database
        db_response = (
            supabase_client.table("resume")
            .insert(
                {
                    "resume_id": resume_id,
                    "user_name": request.user_name,
                    "resume_text": resume_text,
                    "resume_file_paths": storage_path,
                    "resume_metadata": resume_metadata,
                }
            )
            .execute()
        )

        return ResumeUploadResponse(
            resume_id=resume_id,
            resume_text=(
                resume_text[:500] + "..." if len(resume_text) > 500 else resume_text
            ),
            message="Resume uploaded and processed successfully",
        )

    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error processing resume: {str(e)}"
        )


@router.get("/list/{user_name}")
async def list_resumes(user_name: str):
    """Get list of resumes for a user"""
    try:
        response = (
            supabase_client.table("resume")
            .select("resume_id, resume_file_paths, resume_metadata, created_at")
            .eq("user_name", user_name)
            .order("created_at", desc=True)
            .execute()
        )

        return {"resumes": response.data}

    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error fetching resumes: {str(e)}")


@router.get("/{resume_id}")
async def get_resume(resume_id: str):
    """Get full resume details"""
    try:
        response = (
            supabase_client.table("resume")
            .select("*")
            .eq("resume_id", resume_id)
            .single()
            .execute()
        )

        return response.data

    except Exception as e:
        raise HTTPException(status_code=404, detail="Resume not found")


@router.delete("/{resume_id}")
async def delete_resume(resume_id: str):
    """Delete a resume and its associated chat history"""
    try:
        # First, get the resume to find the storage path
        resume_response = (
            supabase_client.table("resume")
            .select("resume_file_paths")
            .eq("resume_id", resume_id)
            .single()
            .execute()
        )

        if not resume_response.data:
            raise HTTPException(status_code=404, detail="Resume not found")

        storage_path = resume_response.data.get("resume_file_paths")

        # Delete from storage if path exists
        if storage_path:
            try:
                supabase_client.storage.from_("resumes").remove([storage_path])
            except Exception as storage_error:
                # Log but don't fail if storage deletion fails
                print(f"Warning: Could not delete file from storage: {storage_error}")

        # Delete associated chat messages
        supabase_client.table("chat").delete().eq("resume_id", resume_id).execute()

        # Delete the resume record
        supabase_client.table("resume").delete().eq("resume_id", resume_id).execute()

        return {"message": "Resume deleted successfully", "resume_id": resume_id}

    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error deleting resume: {str(e)}")
