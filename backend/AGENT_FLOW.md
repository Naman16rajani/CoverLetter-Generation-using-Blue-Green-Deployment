# CoverLetterAgent Flow Diagram

## Agent Workflow Visualization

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

    style A fill:#e1f5ff
    style B fill:#fff3e0
    style C fill:#f3e5f5
    style D fill:#f3e5f5
    style E fill:#e8f5e9
    style F fill:#e8f5e9
    style G fill:#ffe0b2
    style H fill:#fff3e0
    style I fill:#ffccbc
    style J fill:#c8e6c9
```

## Full Data Flow with Services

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

    subgraph External["🌐 External"]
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

    style Frontend fill:#e3f2fd
    style Routes fill:#f5f5f5
    style Services fill:#ffe0b2
    style Agent fill:#f3e5f5
    style External fill:#e8f5e9
```

## State Flow in Agent

```mermaid
graph TD
    State["AgentState<br/>(TypedDict)"]

    Messages["messages:<br/>Sequence[BaseMessage]<br/>(with operator.add)"]
    Resume["resume_text:<br/>str"]
    JobDesc["job_description:<br/>str"]
    Questions["clarifying_questions:<br/>str"]
    Content["generated_content:<br/>str"]
    Latex["latex_output:<br/>str"]
    Errors["latex_errors:<br/>List[str]"]

    State --> Messages
    State --> Resume
    State --> JobDesc
    State --> Questions
    State --> Content
    State --> Latex
    State --> Errors

    Messages -->|accumulates| Analyze["analyze_input_node"]
    Resume --> Analyze
    JobDesc --> Analyze

    Analyze -->|updates| Questions
    Analyze -->|updates| Content

    Content --> Format["formatter_agent_node"]
    Format -->|updates| Latex

    Latex --> Validate["latex_validator_node"]
    Validate -->|if errors| Errors

    style State fill:#f3e5f5
    style Messages fill:#e1f5ff
    style Resume fill:#e8f5e9
    style JobDesc fill:#e8f5e9
    style Questions fill:#fff9c4
    style Content fill:#fff9c4
    style Latex fill:#c8e6c9
    style Errors fill:#ffcdd2
```

## Node Descriptions

| Node                     | Function                       | Input                              | Output                      |
| ------------------------ | ------------------------------ | ---------------------------------- | --------------------------- |
| **analyze_input_node**   | Analyzes user input and resume | Messages, Resume, Job Description  | Updated state with analysis |
| **ask_questions_node**   | Generates clarifying questions | Analyzed state                     | Clarifying questions        |
| **content_agent_node**   | Researches job details         | Job description, DuckDuckGo Search | Researched content          |
| **formatter_agent_node** | Formats content to LaTeX       | Generated content, Templates       | LaTeX output                |
| **merger_node**          | Merges formatted sections      | LaTeX sections                     | Merged LaTeX                |
| **latex_validator_node** | Validates LaTeX syntax         | LaTeX output                       | Valid/Invalid + errors      |
| **latex_fixer_node**     | Fixes LaTeX errors             | LaTeX with errors                  | Fixed LaTeX                 |
| **finalize_output_node** | Returns final LaTeX            | Validated LaTeX                    | LaTeX between markers       |

## Decision Points

1. **should_ask_questions**

   - If YES: Ask user for clarifications
   - If NO: Proceed with available information

2. **should_fix_latex**
   - If YES: Attempt to fix errors and re-validate
   - If NO: Finalize and return output
