from langchain_core.messages.ai import AIMessage
from fastapi import APIRouter, HTTPException
from models import ChatMessageRequest, ChatMessageResponse
from services.supabase_client import supabase_client
from services.latex_service import latex_service
from agent import cover_letter_agent, AgentState
from langchain_core.messages import HumanMessage
import uuid
import re
import logging

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/chat", tags=["chat"])


def extract_cover_letter(text: str) -> tuple[str, str | None]:
    """
    Extract cover letter content from AI output

    Returns:
        Tuple of (full_text, cover_letter_text or None)
    """

    pattern = r"/coverletter-begins\s*(.*?)\s*/coverletter-ends"
    matches = re.findall(pattern, text, re.DOTALL | re.IGNORECASE)

    if matches:
        return text, matches[0].strip()
    return text, None


@router.post("/message", response_model=ChatMessageResponse)
async def send_message(request: ChatMessageRequest):
    """
    Send a message in a chat session

    This endpoint:
    1. Gets the resume text from database
    2. Gets chat history for this session
    3. Runs the LangGraph agent
    4. Saves the message and response to database
    5. Returns the AI response with cover letter (if generated)
    """
    logger.info(f"Request received: {request.model_dump()}")
    logger.info(
        f"Starting message processing for user: {request.user_name}, resume_id: {request.resume_id}, session: {request.chat_session}"
    )

    try:
        logger.info("Step 1: Getting resume text from database")
        # Get resume text
        resume_response = (
            supabase_client.table("resume")
            .select("resume_text")
            .eq("resume_id", request.resume_id)
            .single()
            .execute()
        )

        if not resume_response.data:
            logger.error(f"Resume not found for resume_id: {request.resume_id}")
            raise HTTPException(status_code=404, detail="Resume not found")

        resume_text = resume_response.data["resume_text"]
        logger.info(f"Resume text retrieved successfully, length: {len(resume_text)}")

        logger.info("Step 1.5: Getting user API keys from database")
        # Get user API keys from database
        user_response = (
            supabase_client.table("user")
            .select("api_key_google, api_key_claude, api_key_openai, api_key_ollama")
            .eq("user_name", request.user_name)
            .single()
            .execute()
        )

        if not user_response.data:
            logger.error(f"User not found for user_name: {request.user_name}")
            raise HTTPException(status_code=404, detail="User not found")

        # Extract API keys from database
        api_key_google = user_response.data.get("api_key_google")
        api_key_claude = user_response.data.get("api_key_claude")
        api_key_openai = user_response.data.get("api_key_openai")
        api_key_ollama = user_response.data.get("api_key_ollama")

        logger.info(
            f"API keys retrieved - Google: {bool(api_key_google)}, Claude: {bool(api_key_claude)}, OpenAI: {bool(api_key_openai)}, Ollama: {bool(api_key_ollama)}"
        )

        # Validate that the selected LLM provider has an API key
        if request.llm_provider == "google" and not api_key_google:
            logger.error("Google API key required but not found in database")
            raise HTTPException(
                status_code=400,
                detail="Google API key is required but not configured. Please add your Google Gemini API key.",
            )
        elif request.llm_provider == "claude" and not api_key_claude:
            logger.error("Claude API key required but not found in database")
            raise HTTPException(
                status_code=400,
                detail="Claude API key is required but not configured. Please add your Claude API key.",
            )
        elif request.llm_provider == "openai" and not api_key_openai:
            logger.error("OpenAI API key required but not found in database")
            raise HTTPException(
                status_code=400,
                detail="OpenAI API key is required but not configured. Please add your OpenAI API key.",
            )
        elif request.llm_provider == "ollama" and not api_key_ollama:
            logger.error("Ollama API key required but not found in database")
            raise HTTPException(
                status_code=400,
                detail="Ollama API key is required but not configured. Please add your Ollama API key.",
            )

        logger.info("Step 2: Getting chat history for session")
        # Get chat history for this session
        history_response = (
            supabase_client.table("chat")
            .select("user_message, ai_output")
            .eq("chat_session", request.chat_session)
            .order("created_at", desc=False)
            .execute()
        )
        logger.info(
            f"Chat history retrieved, {len(history_response.data)} messages found"
        )

        # Build message history for agent
        messages = []
        for chat in history_response.data:
            messages.append(HumanMessage(content=chat["user_message"]))
            if chat["ai_output"]:

                messages.append(AIMessage(content=chat["ai_output"]))
        logger.info(f"Built message history with {len(messages)} messages")

        # Add current message
        messages.append(HumanMessage(content=request.user_message))
        logger.info(f"Added current user message: {request.user_message[:100]}...")

        # Extract job description from message if it looks like one
        job_description = ""
        if len(history_response.data) == 0:  # First message
            # Assume first message might contain job description
            job_description = request.user_message
            logger.info("First message - using as job description")

        # Prepare agent state
        state: AgentState = {
            "messages": messages,
            "resume_text": resume_text,
            "job_description": job_description,
            "user_name": request.user_name,
            "resume_id": request.resume_id,
            "chat_session": request.chat_session,
            "llm_provider": request.llm_provider,
            "llm_model": request.llm_model,
            "api_key_google": api_key_google,
            "api_key_claude": api_key_claude,
            "api_key_openai": api_key_openai,
            "api_key_ollama": api_key_ollama,
            "needs_more_info": False,
            "cover_letter_generated": False,
            # Multi-agent fields
            "latex_template": request.latex_template,
            "content_body": None,
            "final_latex": None,
            # LaTeX error handling
            "latex_errors": None,
            "latex_fixed": False,
        }
        logger.info(
            f"Agent state prepared. LLM provider: {request.llm_provider}, model: {request.llm_model}"
        )

        # Run agent
        logger.info("Step 3: Running LangGraph agent")
        try:
            result = cover_letter_agent.run(state)
            logger.info("Agent execution completed successfully")
        except Exception as agent_error:
            logger.error(
                f"Error during agent execution: {str(agent_error)}", exc_info=True
            )
            raise HTTPException(
                status_code=500,
                detail=f"Error during agent execution: {str(agent_error)}",
            )

        # Get AI response (last message)
        ai_response = result["messages"][-1].content
        logger.info(f"AI response generated, length: {len(ai_response)}")

        # Check for cover letter
        logger.info("Step 4: Checking for cover letter content")
        try:
            logger.info(f"AI response: {ai_response}")
            full_text, cover_letter = extract_cover_letter(ai_response)
            if cover_letter:
                logger.info(f"Cover letter found, length: {len(cover_letter)}")
            else:
                logger.info("No cover letter found in response")
        except Exception as e:
            logger.error(f"Error extracting cover letter: {str(e)}", exc_info=True)
            raise HTTPException(
                status_code=500, detail=f"Error extracting cover letter: {str(e)}"
            )

        # Save to database
        logger.info("Step 5: Saving to database")
        try:
            chat_id = str(uuid.uuid4())
            supabase_client.table("chat").insert(
                {
                    "chat_id": chat_id,
                    "user_name": request.user_name,
                    "resume_id": request.resume_id,
                    "user_message": request.user_message,
                    "ai_output": ai_response,
                    "chat_session": request.chat_session,
                }
            ).execute()
            logger.info(f"Message saved to database with chat_id: {chat_id}")
        except Exception as db_error:
            logger.error(f"Error saving to database: {str(db_error)}", exc_info=True)
            raise HTTPException(
                status_code=500, detail=f"Error saving to database: {str(db_error)}"
            )

        # Try to compile LaTeX to PDF if cover letter was generated
        pdf_base64 = None
        if cover_letter:
            logger.info("Step 6: Attempting to compile LaTeX to PDF")
            try:
                success, pdf_data, error = latex_service.latex_to_pdf_base64(
                    cover_letter
                )
                if success:
                    pdf_base64 = pdf_data
                    logger.info("PDF compilation successful")
                else:
                    logger.warning(f"PDF compilation failed: {error}")
            except Exception as pdf_error:
                logger.warning(f"PDF compilation error: {str(pdf_error)}")

        logger.info("Processing completed successfully")
        return ChatMessageResponse(
            chat_id=chat_id,
            ai_output=ai_response,
            has_cover_letter=cover_letter is not None,
            cover_letter_text=cover_letter,
            pdf_base64=pdf_base64,
        )

    except HTTPException:
        logger.warning("HTTPException raised, re-raising")
        raise
    except Exception as e:
        logger.error(f"Unexpected error in send_message: {str(e)}", exc_info=True)
        raise HTTPException(
            status_code=500, detail=f"Error processing message: {str(e)}"
        )


@router.get("/history/{user_name}/{resume_id}")
async def get_chat_sessions(user_name: str, resume_id: str):
    """Get all chat sessions for a user and resume"""
    try:
        response = (
            supabase_client.table("chat")
            .select("chat_session, created_at")
            .eq("user_name", user_name)
            .eq("resume_id", resume_id)
            .order("created_at", desc=True)
            .execute()
        )

        # Group by session
        sessions = {}
        for chat in response.data:
            session_id = chat["chat_session"]
            if session_id not in sessions:
                sessions[session_id] = {
                    "chat_session": session_id,
                    "created_at": chat["created_at"],
                }

        return {"sessions": list(sessions.values())}

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error fetching chat history: {str(e)}"
        )


@router.get("/session/{chat_session}")
async def get_session_messages(chat_session: str):
    """Get all messages in a chat session"""
    try:
        response = (
            supabase_client.table("chat")
            .select("chat_id, user_message, ai_output, created_at")
            .eq("chat_session", chat_session)
            .order("created_at", desc=False)
            .execute()
        )

        return {"messages": response.data}

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error fetching session messages: {str(e)}"
        )


@router.delete("/session/{chat_session}")
async def delete_chat_session(chat_session: str):
    """Delete all messages in a chat session"""
    try:
        response = (
            supabase_client.table("chat")
            .delete()
            .eq("chat_session", chat_session)
            .execute()
        )

        return {
            "message": "Chat session deleted successfully",
            "chat_session": chat_session,
        }

    except Exception as e:
        raise HTTPException(
            status_code=500, detail=f"Error deleting chat session: {str(e)}"
        )
