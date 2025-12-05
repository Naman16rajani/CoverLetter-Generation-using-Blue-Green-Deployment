# Copilot Instructions: AI Cover Letter Generator

## Architecture Overview

- **Monorepo Structure**: `backend/` (FastAPI API + LangGraph agents), `frontend/` (Next.js 14 App Router + Supabase auth), `supabase/` (schema.sql + storage.sql).
- **Core Flow**: Frontend uploads resume → `routes/resume.py` extracts text (`services/pdf_extractor.py`) → stores in Supabase → Chat (`routes/chat.py`) loads state → `CoverLetterAgent` (`backend/agent.py`) runs LangGraph graph → returns LaTeX between `/coverletter-begins` & `/coverletter-ends`.
- **Agent Workflow** (`agent.py`): `StateGraph[AgentState]` (TypedDict w/ `messages: Annotated[Sequence[BaseMessage], operator.add]`):
  1. `analyze_input_node` → conditional `should_ask_questions` → `ask_questions_node` or `content_agent_node` (w/ DuckDuckGoSearchRun).
  2. `formatter_agent_node` (fills LaTeX template from DB or default).
  3. `merger_node` → `latex_validator_node` → conditional `should_fix_latex` → `latex_fixer_node` (loop) → `finalize_output_node`.
- **Multi-LLM**: `services/llm_service.py` factory: `LLMService.get_llm(provider, api_key_*, model)` binds tools; keys from Supabase `user` table.
- **Data**: Supabase (`services/supabase_client.py`): users (api_keys), resumes (text/metadata), chats (sessions).

## Developer Workflows

- **Backend**: `cd backend; pip install -r requirements.txt; cp .env.example .env` (add SUPABASE\_\*); `python main.py` (uvicorn on :8000, /docs).
- **Frontend**: `cd frontend; npm install; cp .env.local.example .env.local` (NEXT*PUBLIC*\*); `npm run dev` (:3000).
- **Supabase Setup**: New project → run `supabase/schema.sql` → `storage.sql`; copy URL/anon_key/service_key to .env(s).
- **Full Local**: Backend + Frontend + Supabase; test via /docs or UI signup/upload/chat.
- **Docker**: `backend/docker-compose.yml`, `frontend/docker-compose.yaml` (secondary).

## Code Conventions & Patterns

- **FastAPI**: Routers in `routes/{feature}.py` (e.g., `router = APIRouter(prefix="/api/resume")`); models in `models.py`; `main.py` includes all.
- **Agents/Nodes**: `llm.invoke(messages)` or `.bind_tools([search])`; prompts from `prompts/{agent}_prompt.py`.
- **Services**: Singleton-like (e.g., `cover_letter_agent = CoverLetterAgent()`); logging via `logger = logging.getLogger(__name__)`.
- **LaTeX**: Compile via `LaTeXService.compile_latex_to_pdf(latex)`; templates in DB `user.cover_letter_template` or `DEFAULT_LATEX_TEMPLATE`.
- **Error Handling**: Agent nodes raise ValueError on missing state; LaTeX errors extracted via regex in `_extract_latex_errors`.
- **No Tests**: Focus on runtime validation (e.g., `get_errors` after edits).

## Integrations & Boundaries

- **Supabase**: RLS-enabled; client in `services/supabase_client.py` (singleton).
- **External**: LangChain deps (`pyproject.toml`); jsPDF (`frontend` client PDF); no shared types (use `lib/types.ts`).
- **Comms**: Frontend → Backend HTTP (CORS to FRONTEND_URL); Backend → Supabase RPC; Agent internal via state.
