from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from routes import resume, chat, user, latex
import os
from dotenv import load_dotenv
import uvicorn

load_dotenv()

app = FastAPI(
    title="Cover Letter Generator API",
    description="AI-powered cover letter generation with conversational agent",
    version="1.0.0",
)

# CORS configuration
frontend_url = os.getenv("FRONTEND_URL", "http://localhost:3000")

app.add_middleware(
    CORSMiddleware,
    allow_origins=[frontend_url, "http://localhost:3000", "http://127.0.0.1:3000"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Include routers
app.include_router(resume.router)
app.include_router(chat.router)
app.include_router(user.router)
app.include_router(latex.router)


@app.get("/")
async def root():
    """Root endpoint"""
    return {
        "message": "Cover Letter Generator API",
        "version": "1.0.0",
        "docs": "/docs",
    }


@app.get("/health")
async def health_check():
    """Health check endpoint"""
    return {"status": "healthy"}


if __name__ == "__main__":

    uvicorn.run(app, host="0.0.0.0", port=8000, reload=True)
