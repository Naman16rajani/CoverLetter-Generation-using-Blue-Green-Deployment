# Frontend - AI Cover Letter Generator

A modern Next.js 14 frontend application with React 19, Tailwind CSS, and Supabase integration for generating AI-powered personalized cover letters.

## Overview

The frontend provides an intuitive user interface for:

- User authentication (signup/login)
- Resume upload and management
- Interactive chat with AI agents
- Real-time cover letter generation
- LaTeX preview and PDF download
- Multi-LLM provider support (OpenAI, Anthropic, Google, Ollama)

## Architecture

### Technology Stack

- **Framework**: Next.js 14 (App Router)
- **UI Library**: React 19
- **Styling**: Tailwind CSS + PostCSS
- **Animations**: Framer Motion
- **Database**: Supabase (PostgreSQL)
- **Authentication**: Supabase Auth
- **PDF Generation**: jsPDF
- **File Upload**: React Dropzone
- **Icons**: Lucide React
- **Type Safety**: TypeScript

### Project Structure

```
frontend/
├── app/                          # Next.js App Router
│   ├── globals.css              # Global styles
│   ├── layout.tsx               # Root layout with theme provider
│   ├── page.tsx                 # Home page
│   ├── auth/
│   │   ├── login/page.tsx       # Login page
│   │   └── signup/page.tsx      # Signup page
│   ├── chat/
│   │   └── page.tsx             # Main chat/generation interface
│   └── api/
│       ├── health/route.ts      # Health check endpoint
│       ├── latex/
│       │   ├── compile/route.ts # LaTeX compilation
│       │   ├── to-pdf/route.ts  # LaTeX to PDF conversion
│       │   └── validate/route.ts# LaTeX validation
├── components/                  # Reusable React components
│   ├── ApiKeyModal.tsx          # API key management modal
│   ├── ChatMessage.tsx          # Individual chat message display
│   ├── CoverLetterPreview.tsx   # LaTeX preview component
│   ├── DownloadButtons.tsx      # Download LaTeX/PDF buttons
│   ├── HistorySidebar.tsx       # Chat history sidebar
│   ├── LaTeXEditor.tsx          # LaTeX source editor
│   ├── ModelProviderButtons.tsx # LLM provider selector
│   ├── ResumeUploader.tsx       # Resume upload component
│   ├── ThemeProvider.tsx        # Dark/light theme provider
│   └── ThemeToggle.tsx          # Theme switcher button
├── lib/                         # Utility functions and types
│   ├── api.ts                   # API client functions
│   ├── supabase.ts              # Supabase client initialization
│   ├── types.ts                 # TypeScript type definitions
│   └── utils.ts                 # Helper utilities
├── package.json                 # Dependencies and scripts
├── tsconfig.json                # TypeScript configuration
├── tailwind.config.ts           # Tailwind CSS configuration
├── next.config.js               # Next.js configuration
├── docker-compose.yaml          # Docker setup
└── Dockerfile                   # Container image
```

### Core Components

#### Authentication Components

- **Login/Signup Pages**: Supabase authentication UI
- **Protected Routes**: Chat page requires authentication

#### Main Features

- **ResumeUploader**: Drag-and-drop resume upload
- **ChatMessage**: Displays user/assistant messages with formatting
- **CoverLetterPreview**: Real-time LaTeX rendering
- **LaTeXEditor**: Source code editor with syntax highlighting
- **DownloadButtons**: Export as LaTeX or PDF
- **HistorySidebar**: Previous chat sessions
- **ModelProviderButtons**: Switch between LLM providers
- **ApiKeyModal**: Manage API keys for different providers

### Data Flow Architecture

```mermaid
graph TD
    A["👤 User"]
    B["🖥️ Frontend UI<br/>(Next.js Components)"]
    C["🔐 Supabase Auth"]
    D["📤 Resume Uploader"]
    E["💬 Chat Interface"]
    F["🤖 API Request<br/>to Backend"]

    G["Backend API<br/>(FastAPI)"]
    H["🧠 CoverLetterAgent<br/>(LangGraph)"]
    I["🗄️ Supabase DB<br/>(Store data)"]
    J["🌐 External Services<br/>(LLMs, Search)"]

    K["📊 LaTeX Output"]
    L["🎨 Preview<br/>(Browser Render)"]
    M["📥 Download<br/>PDF/LaTeX"]

    A --> B
    B --> C
    B --> D
    D --> I

    A --> E
    E --> F
    F --> G
    G --> H
    H --> J
    H --> I

    G -->|Returns LaTeX| K
    K --> L
    L --> M

```

### API Integration Architecture

```mermaid
graph LR
    subgraph Frontend["🖥️ Frontend<br/>(Next.js)"]
        UI["UI Components"]
        API["lib/api.ts<br/>(API Client)"]
        State["Component State<br/>& Hooks"]
    end

    subgraph Backend["🚀 Backend<br/>(FastAPI)"]
        Resume_Route["routes/resume.py"]
        Chat_Route["routes/chat.py"]
        Latex_Route["routes/latex.py"]
        User_Route["routes/user.py"]
    end

    subgraph Internal["🔄 Internal APIs<br/>(Next.js)"]
        Health["api/health"]
        Compile["api/latex/compile"]
        ToPDF["api/latex/to-pdf"]
        Validate["api/latex/validate"]
    end

    subgraph External["🌐 External<br/>Services"]
        Supabase_Auth["Supabase Auth"]
        Supabase_DB["Supabase DB"]
        LLMs["LLM Providers"]
    end

    UI --> API
    API --> Resume_Route
    API --> Chat_Route
    API --> Latex_Route
    API --> User_Route

    UI --> Health
    UI --> Compile
    UI --> ToPDF
    UI --> Validate

    API --> Supabase_Auth
    API --> Supabase_DB

    Latex_Route --> LLMs
    Chat_Route --> LLMs

    Compile --> Backend
    ToPDF --> Backend
    Validate --> Backend

```

## API Endpoints

### Backend API (`/api` from backend)

| Endpoint              | Method   | Purpose                                     |
| --------------------- | -------- | ------------------------------------------- |
| `/api/resume`         | POST     | Upload resume and extract text              |
| `/api/chat`           | POST     | Send chat message and generate cover letter |
| `/api/user/api-keys`  | GET/POST | Manage user API keys                        |
| `/api/user/profile`   | GET      | Fetch user profile                          |
| `/api/latex/compile`  | POST     | Compile LaTeX to PDF                        |
| `/api/latex/validate` | POST     | Validate LaTeX syntax                       |

### Frontend Internal API (`/api` from frontend)

| Endpoint              | Method | Purpose                                |
| --------------------- | ------ | -------------------------------------- |
| `/api/health`         | GET    | Backend health check                   |
| `/api/latex/compile`  | POST   | Request LaTeX compilation from backend |
| `/api/latex/to-pdf`   | POST   | Convert LaTeX to PDF via jsPDF         |
| `/api/latex/validate` | POST   | Request LaTeX validation               |

## Setup & Installation

### Prerequisites

- Node.js 18+ (or use `nvm`)
- npm or yarn
- Docker & Docker Compose (optional, for containerized setup)

### Local Development

1. **Clone and navigate to frontend**:

   ```bash
   cd frontend
   ```

2. **Install dependencies**:

   ```bash
   npm install
   ```

3. **Create `.env.local` with environment variables**:

   ```env
   NEXT_PUBLIC_SUPABASE_URL=your_supabase_url
   NEXT_PUBLIC_SUPABASE_ANON_KEY=your_supabase_anon_key
   NEXT_PUBLIC_BACKEND_URL=http://localhost:8000
   NEXT_PUBLIC_APP_NAME=AI Cover Letter Generator
   ```

4. **Run development server**:
   ```bash
   npm run dev
   ```
   Access at `http://localhost:3000`

### Docker Setup

1. **Build and run with Docker Compose**:

   ```bash
   docker-compose up --build
   ```

   Application will be available at `http://localhost:3000`

2. **Stop the containers**:
   ```bash
   docker-compose down
   ```

## Component Documentation

### ResumeUploader

Handles resume file uploads with drag-and-drop support.

- Accepts PDF, DOCX, DOC files
- Extracts text via backend API
- Stores in Supabase

### ChatMessage

Displays individual messages in the conversation.

- Markdown rendering for assistant messages
- LaTeX code block support
- Copy-to-clipboard functionality

### CoverLetterPreview

Real-time LaTeX preview with browser rendering.

- Syntax highlighting
- Error display
- Live update on LaTeX changes

### LaTeXEditor

Source code editor for manual LaTeX editing.

- Line numbers
- Syntax highlighting
- Auto-save to state

### ModelProviderButtons

Switch between available LLM providers.

- OpenAI
- Anthropic Claude
- Google Gemini
- Ollama (local)

### ApiKeyModal

Manage API keys for different providers.

- Secure storage in Supabase
- Per-user API keys
- Provider switching

## Features

### Authentication Flow

```mermaid
graph TD
    A["User"] --> B["Signup/Login Page"]
    B --> C{"Authenticated?"}
    C -->|No| B
    C -->|Yes| D["Chat Interface"]
    D --> E["Resume Upload"]
    E --> F["Generate Cover Letter"]
    F --> G["Preview & Download"]
```

### Cover Letter Generation Flow

```mermaid
graph TD
    A["Upload Resume"] --> B["Extract Resume Text"]
    B --> C["Store in Supabase"]
    C --> D["Enter Job Description"]
    D --> E["Select LLM Provider"]
    E --> F["Send to Backend API"]
    F --> G["CoverLetterAgent<br/>Processes Request"]
    G --> H["Returns LaTeX"]
    H --> I["Display in Preview"]
    I --> J["Download as PDF<br/>or LaTeX"]
```

## Environment Variables

| Variable                        | Required | Description                                             |
| ------------------------------- | -------- | ------------------------------------------------------- |
| `NEXT_PUBLIC_SUPABASE_URL`      | Yes      | Supabase project URL                                    |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Yes      | Supabase anonymous key                                  |
| `NEXT_PUBLIC_BACKEND_URL`       | Yes      | Backend API URL                                         |
| `NEXT_PUBLIC_APP_NAME`          | No       | Application name (default: "AI Cover Letter Generator") |

## Build & Deployment

### Production Build

```bash
npm run build
npm start
```

### Docker Build

```bash
docker build -t coverletter-frontend:latest .
docker run -p 3000:3000 -e NEXT_PUBLIC_SUPABASE_URL=... -e NEXT_PUBLIC_SUPABASE_ANON_KEY=... -e NEXT_PUBLIC_BACKEND_URL=... coverletter-frontend:latest
```

## Development Scripts

```bash
npm run dev      # Start development server
npm run build    # Build for production
npm start        # Start production server
npm run lint     # Run ESLint
npm run upgrade  # Upgrade all dependencies
```

## Browser Support

- Chrome/Edge 90+
- Firefox 88+
- Safari 14+
- Mobile browsers (iOS Safari, Chrome Mobile)

## Troubleshooting

### Cannot connect to backend

- Ensure backend is running on `http://localhost:8000`
- Check `NEXT_PUBLIC_BACKEND_URL` in `.env.local`
- Verify CORS is enabled on backend

### Supabase authentication fails

- Verify `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY`
- Check Supabase project is active
- Clear browser cookies and try again

### LaTeX compilation fails

- Verify LaTeX syntax is correct
- Check backend LaTeX service is running
- Review error messages in browser console

### Resume upload fails

- Ensure file is PDF, DOCX, or DOC
- Check file size (max 10MB)
- Verify backend is accessible

## Performance Optimization

- **Code Splitting**: Route-based code splitting via Next.js
- **Image Optimization**: Automatic image optimization
- **CSS**: Tailwind CSS with PurgeCSS for minimal bundle
- **Lazy Loading**: Components lazy-loaded where appropriate

## Security

- **Authentication**: Supabase Auth with JWT tokens
- **HTTPS**: Required in production
- **API Keys**: Stored securely in Supabase
- **Input Validation**: Client-side and server-side validation
- **CORS**: Configured to allow only trusted origins

