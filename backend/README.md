# Backend Setup and Running via Docker

This backend is built with FastAPI and LangGraph agents for AI-powered cover letter generation.

## Architecture

### Overview

The backend is a FastAPI-based application that leverages LangGraph agents to generate personalized cover letters. It processes resume uploads, manages chat sessions, and compiles LaTeX documents. The system integrates with Supabase for data storage and supports multiple LLM providers for AI-powered content generation.

### Core Components

- **FastAPI Routes** (`routes/`): Handle HTTP endpoints for resume processing, chat interactions, user management, and LaTeX operations.
  - `resume.py`: Resume upload and text extraction.
  - `chat.py`: Chat session management and agent invocation.
  - `user.py`: User authentication and API key management.
  - `latex.py`: LaTeX compilation and validation.
- **Services** (`services/`): Utility modules for core functionalities.
  - `pdf_extractor.py`: Extracts text from PDF and DOCX resumes.
  - `llm_service.py`: Factory for LLM instances (OpenAI, Anthropic, Google, etc.) with tool binding.
  - `supabase_client.py`: Client for Supabase database operations (users, resumes, chats).
  - `latex_service.py`: Compiles LaTeX to PDF and validates syntax.
- **Agent** (`agent.py`): LangGraph-based CoverLetterAgent orchestrating the generation workflow.
- **Models** (`models.py`): Pydantic models for request/response validation.
- **Configuration** (`config.py`): Application settings and environment variable management.
- **Prompts** (`prompts/`): Template prompts for different agent nodes.

### Agent Workflow

The `CoverLetterAgent` uses a `StateGraph[AgentState]` with the following workflow:

1. **analyze_input_node**: Analyzes user input and resume data.
2. **Conditional (should_ask_questions)**:
   - **Yes**: `ask_questions_node` - Generates clarifying questions for the user.
   - **No**: `content_agent_node` - Researches job details using DuckDuckGo search.
3. **formatter_agent_node**: Formats researched content into LaTeX using templates from database or defaults.
4. **merger_node**: Merges formatted content.
5. **latex_validator_node**: Validates LaTeX syntax.
6. **Conditional (should_fix_latex)**:
   - **Yes**: `latex_fixer_node` - Fixes LaTeX errors (loops until valid).
   - **No**: `finalize_output_node` - Returns final LaTeX between `/coverletter-begins` and `/coverletter-ends`.

### Data Flow

1. Frontend uploads resume → `routes/resume.py` → `services/pdf_extractor.py` → Stores in Supabase.
2. Chat initiated → `routes/chat.py` → Loads state → Invokes `CoverLetterAgent`.
3. Agent runs LangGraph graph → Returns LaTeX.
4. LaTeX compiled to PDF via `services/latex_service.py`.

### Agent Workflow Diagram

```mermaid
graph TD
    A["📥 analyze_input_node<br/>(Analyze user input<br/>& resume data)"]
    B{"❓ should_ask_questions?"}
    C["❓ ask_questions_node<br/>(Generate clarifying<br/>questions)"]
    D["🔍 content_agent_node<br/>(Research with<br/>DuckDuckGo Search)"]
    E["📝 formatter_agent_node<br/>(Format to LaTeX<br/>using templates)"]
    F["🔗 merger_node<br/>(Merge formatted<br/>content)"]
    G["✅ latex_validator_node<br/>(Validate LaTeX<br/>syntax)"]
    H{"🐛 should_fix_latex?"}
    I["🔧 latex_fixer_node<br/>(Fix LaTeX<br/>errors)"]
    J["✨ finalize_output_node<br/>(Return LaTeX<br/>/coverletter-begins<br/>to<br/>/coverletter-ends)"]

    A --> B
    B -->|Yes| C
    B -->|No| D
    C --> E
    D --> E
    E --> F
    F --> G
    G --> H
    H -->|Yes| I
    I --> G
    H -->|No| J


```

### Full System Architecture Diagram

```mermaid
graph LR
    subgraph Frontend["🖥️ Frontend"]
        UI["Upload Resume/<br/>Chat Interface"]
    end

    subgraph Routes["🛣️ FastAPI Routes"]
        Resume["routes/resume.py"]
        Chat["routes/chat.py"]
        Latex["routes/latex.py"]
    end

    subgraph Services["⚙️ Services"]
        PDF["pdf_extractor.py<br/>(Extract text)"]
        LLM["llm_service.py<br/>(LLM factory)"]
        DB["supabase_client.py<br/>(Database)"]
        LaTeX["latex_service.py<br/>(Compile PDF)"]
    end

    subgraph Agent["🤖 CoverLetterAgent"]
        SG["StateGraph<br/>with Nodes"]
    end

    subgraph External["🌐 External Services"]
        Supabase["Supabase<br/>(users, resumes,<br/>chats)"]
        LLMs["LLM Providers<br/>(OpenAI,<br/>Anthropic,<br/>Google)"]
        Search["DuckDuckGo<br/>(Search)"]
    end

    UI --> Resume
    UI --> Chat
    Resume --> PDF
    PDF --> DB
    DB --> Supabase

    Chat --> SG
    SG --> LLM
    LLM --> LLMs
    SG --> Search

    SG --> Latex
    Latex --> LaTeX
    LaTeX --> UI

    DB --> Chat
    DB --> LLM

   
```

## Prerequisites

- Docker
- Docker Compose

## Setup

1. Clone the repository and navigate to the backend directory:

   ```bash
   cd backend
   ```

2. Create a `.env` file in the backend directory with the required environment variables:
   ```env
    SUPABASE_URL=your_supabase_url
    SUPABASE_SERVICE_KEY=your_supabase_service_role_key
    FRONTEND_URL=http://localhost:3000
   ```
   Replace the placeholder values with your actual Supabase credentials.

## Running with Docker

1. Build and start the backend service:

   ```bash
   docker-compose up --build
   ```

   This will:

   - Build the Docker image using the multi-stage Dockerfile (with uv for dependency management)
   - Start the container on port 8000
   - Run the FastAPI application with uvicorn

2. The application will be available at:
   - API: http://localhost:8000
   - Interactive API docs: http://localhost:8000/docs
   - Alternative docs: http://localhost:8000/redoc

## Health Check

The container includes a health check that verifies the API is responding at `/docs`. You can monitor the health with:

```bash
docker-compose ps
```

## Stopping the Service

To stop the running containers:

```bash
docker-compose down
```

## Development Notes

- The Dockerfile uses a multi-stage build for optimized image size.
- Dependencies are managed with `uv` for faster installs.
- The application runs as a non-root user for security.
- Logs can be viewed with `docker-compose logs backend`.

## Troubleshooting

- If the build fails, ensure Docker has sufficient resources.
- Check the `.env` file for correct Supabase credentials.
- Verify that port 8000 is not in use by other services.
