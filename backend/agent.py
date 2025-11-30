from typing import TypedDict, Annotated, Sequence, Optional
from langgraph.graph import StateGraph, END
from langchain_core.messages import BaseMessage, HumanMessage, AIMessage
from langchain_community.tools import DuckDuckGoSearchRun
from services.llm_service import LLMService
from services.latex_service import LaTeXService
from services.supabase_client import supabase_client
import operator
import logging
import re
from datetime import datetime

logger = logging.getLogger(__name__)

# Default LaTeX cover letter template
DEFAULT_LATEX_TEMPLATE = r"""
\documentclass[11pt,a4paper]{letter}
\usepackage[utf8]{inputenc}
\usepackage[T1]{fontenc}
\usepackage{geometry}
\usepackage{hyperref}

\geometry{
  left=1in,
  right=1in,
  top=1in,
  bottom=1in
}

\begin{document}

\begin{letter}{
  \textbf{__COMPANY_NAME__}\\
  __COMPANY_ADDRESS__
}

\date{__CURRENT_DATE__}

\opening{Dear Hiring Manager,}

__COVER_LETTER_BODY__

\closing{Sincerely,}

\vspace{2em}
\textbf{__USER_NAME__}

\end{letter}
\end{document}
"""


class AgentState(TypedDict):
    """State for the cover letter generation agent"""

    messages: Annotated[Sequence[BaseMessage], operator.add]
    resume_text: str
    job_description: Optional[str]
    user_name: str
    resume_id: str
    chat_session: str
    llm_provider: str
    llm_model: Optional[str]
    api_key_google: Optional[str]
    api_key_claude: Optional[str]
    api_key_openai: Optional[str]
    api_key_ollama: Optional[str]
    needs_more_info: bool
    cover_letter_generated: bool
    # Multi-agent workflow fields
    latex_template: Optional[str]
    content_body: Optional[str]
    final_latex: Optional[str]
    # LaTeX error handling
    latex_errors: Optional[str]
    latex_fixed: bool


class CoverLetterAgent:
    """Multi-Agent LangGraph workflow for cover letter generation

    Workflow:
    1. Content Agent: Writes cover letter content with web search for company research
    2. Formatter Agent: Fills template from database with generated content
    3. LaTeX Validator: Compiles and checks for errors
    4. LaTeX Fixer Agent: Fixes LaTeX errors if any
    5. Finalize: Returns result to user
    """

    def __init__(self):
        self.search_tool = DuckDuckGoSearchRun(backend="mojeek")
        logger.info(f"Search tool initialized: {self.search_tool.name}")
        self.graph = self._create_graph()

    def _create_graph(self) -> StateGraph:
        """Create the LangGraph workflow"""
        workflow = StateGraph(AgentState)

        # Add nodes
        workflow.add_node("analyze_input", self.analyze_input_node)
        workflow.add_node("ask_questions", self.ask_questions_node)
        workflow.add_node("content_agent", self.content_agent_node)
        workflow.add_node("formatter_agent", self.formatter_agent_node)
        workflow.add_node("merger_node", self.merger_node)
        workflow.add_node("latex_validator", self.latex_validator_node)
        workflow.add_node("latex_fixer", self.latex_fixer_node)
        workflow.add_node("finalize_output", self.finalize_output_node)

        # Set entry point
        workflow.set_entry_point("analyze_input")

        # Add conditional edges
        workflow.add_conditional_edges(
            "analyze_input",
            self.should_ask_questions,
            {"ask": "ask_questions", "generate": "content_agent"},
        )

        workflow.add_edge("ask_questions", END)
        workflow.add_edge("content_agent", "formatter_agent")
        workflow.add_edge("formatter_agent", "merger_node")
        workflow.add_edge("merger_node", "latex_validator")

        # Conditional edge for LaTeX validation
        workflow.add_conditional_edges(
            "latex_validator",
            self.should_fix_latex,
            {"fix": "latex_fixer", "continue": "finalize_output"},
        )

        workflow.add_edge("latex_fixer", "latex_validator")  # Re-validate after fixing
        workflow.add_edge("finalize_output", END)

        return workflow.compile()

    def _get_llm(self, state: AgentState, temperature: float = 0.7):
        """Get LLM instance from state"""
        llm = LLMService.get_llm(
            provider=state["llm_provider"],
            api_key_google=state.get("api_key_google"),
            api_key_claude=state.get("api_key_claude"),
            api_key_openai=state.get("api_key_openai"),
            api_key_ollama=state.get("api_key_ollama"),
            temperature=temperature,
            model=state.get("llm_model"),
        ).bind_tools([self.search_tool])

        logger.info(
            f"LLM bound with tools: {[tool.name for tool in [self.search_tool]]}"
        )
        return llm

    def _execute_tool_calls(self, response) -> str:
        """Execute tool calls and return results"""
        tool_results = []

        # Debug logging
        logger.info(f"Response type: {type(response)}")
        logger.info(f"Response attributes: {dir(response)}")

        if hasattr(response, "tool_calls") and response.tool_calls:
            logger.info(f"Found {len(response.tool_calls)} tool calls")
            for i, tool_call in enumerate(response.tool_calls):
                logger.info(f"Tool call {i}: {tool_call}")
                try:
                    # Handle different tool call formats
                    if isinstance(tool_call, dict):
                        tool_name = tool_call.get("name")
                        tool_args = tool_call.get(
                            "args", tool_call.get("arguments", {})
                        )
                    else:
                        # Fallback for other formats
                        tool_name = getattr(tool_call, "name", None)
                        tool_args = getattr(
                            tool_call, "args", getattr(tool_call, "arguments", {})
                        )

                    logger.info(f"Executing tool: {tool_name} with args: {tool_args}")

                    if tool_name in [
                        "duckduckgo_search",
                        "duckduckgo",
                        "search",
                        self.search_tool.name,
                    ]:
                        # Extract query from tool args
                        if isinstance(tool_args, dict) and "query" in tool_args:
                            query = tool_args["query"]
                        elif isinstance(tool_args, str):
                            query = tool_args
                        else:
                            query = str(tool_args)

                        logger.info(f"Searching for: {query}")

                        # Execute the search
                        result = self.search_tool.invoke(query)
                        tool_results.append(result)  # Return raw result
                        logger.info(
                            f"Tool execution successful, result length: {len(result)}"
                        )
                    else:
                        logger.warning(f"Unknown tool called: {tool_name}")
                        tool_results.append(f"Unknown tool: {tool_name}")

                except Exception as e:
                    logger.error(f"Tool execution failed: {str(e)}")
                    tool_results.append(f"Tool execution failed: {str(e)}")
        else:
            logger.info("No tool_calls attribute found on response")

        return "\n".join(tool_results) if tool_results else ""

    def _extract_response_content(self, response) -> str:
        """Extract content from LLM response (handles different formats and tool calls)"""
        # First check for tool calls and execute them
        tool_results = self._execute_tool_calls(response)
        if tool_results:
            logger.info("Tool calls executed, returning results")
            return tool_results

        # If no tool calls, extract regular content
        if hasattr(response, "content"):
            if isinstance(response.content, list) and len(response.content) > 0:
                first_item = response.content[0]
                if isinstance(first_item, dict) and "text" in first_item:
                    return first_item["text"]
                return str(first_item)
            elif isinstance(response.content, str):
                return response.content
            return str(response.content)
        return str(response)

    def _get_user_template_from_db(self, user_name: str) -> Optional[str]:
        """Fetch user's cover letter template from database"""
        try:
            response = (
                supabase_client.table("user")
                .select("cover_letter_template")
                .eq("user_name", user_name)
                .single()
                .execute()
            )
            if response.data:
                return response.data.get("cover_letter_template")
        except Exception as e:
            logger.error(f"Error fetching template from database: {str(e)}")
        return None

    def analyze_input_node(self, state: AgentState) -> AgentState:
        """Analyze user input to determine next action"""
        messages = state["messages"]
        last_message = messages[-1] if messages else None
        job_description = state.get("job_description", "")

        if not job_description or job_description.strip() == "":
            state["needs_more_info"] = True
        else:
            if last_message and isinstance(last_message, HumanMessage):
                content = last_message.content.lower()
                generate_keywords = [
                    "generate",
                    "create",
                    "make",
                    "write",
                    "yes",
                    "sure",
                    "go ahead",
                ]
                state["needs_more_info"] = not any(
                    kw in content for kw in generate_keywords
                )
            else:
                state["needs_more_info"] = True

        state["latex_fixed"] = False
        return state

    def should_ask_questions(self, state: AgentState) -> str:
        """Determine if we should ask questions or generate cover letter"""
        return "ask" if state["needs_more_info"] else "generate"

    def should_fix_latex(self, state: AgentState) -> str:
        """Determine if LaTeX needs fixing"""
        if state.get("latex_errors") and not state.get("latex_fixed"):
            return "fix"
        return "continue"

    def ask_questions_node(self, state: AgentState) -> AgentState:
        """Ask clarifying questions to the user"""
        logger.info("ask_questions_node: Starting")

        llm = self._get_llm(state)
        resume_text = state["resume_text"]
        job_description = state.get("job_description", "")

        system_prompt = f"""You are a helpful cover letter assistant. Your goal is to gather necessary information to write an excellent cover letter.

Resume Summary:
{resume_text}

Job Description:
{job_description if job_description else "Not provided yet"}

Based on the conversation history and available information, ask helpful questions to gather what's needed for a cover letter. 
If you don't have the job description, ask for it first.
If you have everything needed, confirm with the user if they're ready to generate the cover letter.
Be conversational and friendly."""

        conversation = [{"role": "system", "content": system_prompt}]
        for msg in state["messages"]:
            if isinstance(msg, HumanMessage):
                conversation.append({"role": "user", "content": msg.content})
            elif isinstance(msg, AIMessage):
                conversation.append({"role": "assistant", "content": msg.content})

        response = llm.invoke(conversation)

        if not isinstance(state["messages"], list):
            state["messages"] = list(state["messages"])
        state["messages"].append(AIMessage(content=response.content))
        state["cover_letter_generated"] = False

        return state

    def content_agent_node(self, state: AgentState) -> AgentState:
        """Content Agent: Generates cover letter body with web search for company research"""
        logger.info("content_agent_node: Starting with web search")

        llm = self._get_llm(state, temperature=0.7)

        resume_text = state["resume_text"]
        job_description = state.get("job_description", "")

        # Build additional context from conversation
        additional_context = "\n".join(
            f"User: {msg.content}"
            for msg in state["messages"]
            if isinstance(msg, HumanMessage)
        )

        content_prompt = f"""You are the CONTENT AGENT. Generate ONLY the body paragraphs for a cover letter.

YOUR SOLE RESPONSIBILITY: You create tailored, human-sounding cover letters for [USER_NAME] using a provided job description. Always extract the Job Title and Company Name from the job description. If either is missing or ambiguous, generate a suitable default value. Keep every letter in range of 450 words.

First, you should research the company to personalize the cover letter. Use the duckduckgo_search tool to find recent company information.

JOB DESCRIPTION TO ANALYZE:
{job_description}

SEARCH INSTRUCTIONS: Use the duckduckgo_search tool to search for:
1. "{job_description[:100] if job_description else 'company'} company news 2025" - recent achievements and news
2. "{job_description[:100] if job_description else 'company'} company culture values" - company values and culture
3. "{job_description[:100] if job_description else 'company'} recent product launches" - new products or features 
What to write
- Begin with: "Hi, my name is [USER_NAME], and I'm applying for the [Job Title] position at [Company Name]." Then pivot into an engaging hook that connects [USER_NAME]’s background to the company’s mission or a recent, role-relevant company achievement you find online.
- Two body paragraphs: highlight 3–4 specific achievements from [USER_NAME]’s background that map to the job requirements. For each, briefly state the challenge, the solution/what he built, and the measurable impact (with the metrics provided below). Select the strongest items based on the job description; do not repeat similar points.
- Closing: restate enthusiasm, preview the value [USER_NAME] brings, and end with a clear call to action (e.g., to connect for an interview).
Tone and style
- Professional yet enthusiastic; write like a thoughtful colleague. Use contractions (I'm, I've, don't). Vary sentence length; mix punchy and longer sentences. Confident but never arrogant. Avoid repetitive sentence starters (don’t overuse “I am/I was”). Use active voice. Avoid robotic phrasing.
Strict rules
- Max 350 words. Use only standard keyboard characters. Do not use the em dash character. Never invent roles, projects, skills, or metrics. Integrate keywords from the job description naturally without forcing them. If you reference company achievements, ensure they’re factual and recent; include the month and year if available.
Company research
- Use the browser to find the company’s most recent, role- or team-relevant achievement (product launch, funding, tech milestone, hiring news, engineering blog post). Prefer sources within the last 12 months; compare publish dates to confirm recency. Weave it in naturally (one concise sentence) without sounding promotional.
Process
1) Parse the job description to identify responsibilities, required skills, and impact areas. 2) Choose 3–4 matching achievements from [USER_NAME]’s background below. 3) Draft the letter per structure and tone. 4) Double-check word count and the "no em dash" rule. 5) Output plain text with paragraphs separated by blank lines—no bullets.
Candidate details (use only what is below; do not fabricate)
RESUME:
{resume_text}


ADDITIONAL CONTEXT:
{additional_context}

INSTRUCTIONS: First use the search tool if needed to gather company information, then generate the cover letter body paragraphs."""

        logger.info("content_agent_node: Generating content")

        # First call: LLM may use tools to gather information
        response = llm.invoke([{"role": "user", "content": content_prompt}])

        # Check if tool calls were made
        tool_results = self._execute_tool_calls(response)
        content_body = ""

        if tool_results:
            logger.info(
                "content_agent_node: Tool calls executed, now generating content with results"
            )

            # Second call: Generate content using the tool results
            enhanced_prompt = f"""{content_prompt}

COMPANY RESEARCH RESULTS FROM WEB SEARCH:
{tool_results}

Now generate the cover letter body paragraphs using the research results above."""

            final_response = llm.invoke([{"role": "user", "content": enhanced_prompt}])
            content_body = self._extract_response_content(final_response)
        else:
            logger.info(
                "content_agent_node: No tool calls made, checking for direct content"
            )
            # No tool calls, extract content directly
            content_body = self._extract_response_content(response)

            # If still no content, try a fallback approach without tools
            if not content_body or content_body.strip() == "":
                logger.info(
                    "content_agent_node: No content from first attempt, trying fallback without tools"
                )
                fallback_llm = self._get_llm(
                    state, temperature=0.7
                )  # Get LLM without tools
                fallback_response = fallback_llm.invoke(
                    [{"role": "user", "content": content_prompt}]
                )
                content_body = self._extract_response_content(fallback_response)

        logger.info(
            f"content_agent_node: Content generated, length: {len(content_body)}"
        )
        state["content_body"] = content_body

        return state

    def formatter_agent_node(self, state: AgentState) -> AgentState:
        """Formatter Agent: Fills LaTeX template with generated content"""
        logger.info("formatter_agent_node: Starting")

        content_body = state.get("content_body", "")
        if not content_body:
            raise ValueError("No content body available from Content Agent")

        # Get template: first from state (request), then from database, finally default
        user_template = state.get("latex_template")

        if not user_template or not user_template.strip():
            # Try to get from database
            user_template = self._get_user_template_from_db(state["user_name"])
            logger.info(
                f"formatter_agent_node: Template from DB: {bool(user_template)}"
            )

        if not user_template or not user_template.strip():
            user_template = DEFAULT_LATEX_TEMPLATE
            logger.info("formatter_agent_node: Using default template")

        # Get current date
        current_date = datetime.now().strftime("%B %d, %Y")

        # Use LLM to intelligently fill the template
        llm = self._get_llm(state, temperature=0.2)

        formatter_prompt = f"""You are a LaTeX formatter agent. Fill in the template with the provided content.

TEMPLATE:
{user_template}

CONTENT TO INSERT:
{content_body}

USER DETAILS: {state['resume_text']}
CURRENT DATE: {current_date}

JOB DESCRIPTION (extract company name and address if available):
{state.get('job_description', '')}

INSTRUCTIONS:
1. Replace all the placeholders with the appropriate values
2. In place of body of cover letter, use \\coverletter-body
3. Ensure all LaTeX syntax is correct
4. Output ONLY the complete LaTeX code, no explanations
5. Do NOT wrap in markdown code blocks
Make sure to include the \\coverletter-body in the final LaTeX code and all instructions are followed.

Output the filled LaTeX template:"""

        response = llm.invoke([{"role": "user", "content": formatter_prompt}])
        filled_latex = self._extract_response_content(response)

        # Clean up any markdown code blocks
        if filled_latex.startswith("```"):
            lines = filled_latex.split("\n")
            if lines[0].startswith("```"):
                lines = lines[1:]
            if lines and lines[-1].strip() == "```":
                lines = lines[:-1]
            filled_latex = "\n".join(lines)

        logger.info(
            f"formatter_agent_node: Template filled, length: {len(filled_latex)}"
        )
        state["final_latex"] = filled_latex

        return state

    def merger_node(self, state: AgentState) -> AgentState:
        """Merger Agent: Merges the cover letter body and the LaTeX template"""
        logger.info("merger_node: Starting")

        content_body = state.get("content_body", "")
        final_latex = state.get("final_latex", "")

        if not content_body or not final_latex:
            raise ValueError("No content body or final LaTeX available")
        logger.info(f"merger_node: Content body length: {len(content_body)}")
        logger.info(f"merger_node: Final LaTeX length: {len(final_latex)}")
        logger.info(f"merger_node: Merging content body into final LaTeX")

        merged_latex = final_latex.replace("\\coverletter-body", content_body)
        logger.info(f"merger_node: Merged LaTeX length: {len(merged_latex)}")
        state["final_latex"] = merged_latex
        return state

    def latex_validator_node(self, state: AgentState) -> AgentState:
        """Validate LaTeX by attempting compilation and extracting errors"""
        logger.info("latex_validator_node: Starting validation")

        final_latex = state.get("final_latex", "")
        if not final_latex:
            raise ValueError("No LaTeX code to validate")

        # Try to compile and get errors
        success, pdf_bytes, error = LaTeXService.compile_latex_to_pdf(final_latex)

        if success:
            logger.info("latex_validator_node: LaTeX compilation successful")
            state["latex_errors"] = None
        else:
            # Extract only error lines from the log
            if error:
                error_lines = self._extract_latex_errors(error)
                state["latex_errors"] = error_lines
                logger.warning(
                    f"latex_validator_node: Errors found: {error_lines[:500]}"
                )
            else:
                state["latex_errors"] = "Unknown compilation error"

        return state

    def _extract_latex_errors(self, log_content: str) -> str:
        """Extract only error messages from LaTeX log"""
        error_patterns = [
            r"^!.*$",  # Lines starting with !
            r"^l\.\d+.*$",  # Line number references
            r".*Error.*",
            r".*Missing.*",
            r".*Undefined.*",
            r".*Illegal.*",
        ]

        lines = log_content.split("\n")
        error_lines = []

        for i, line in enumerate(lines):
            for pattern in error_patterns:
                if re.match(pattern, line, re.IGNORECASE):
                    # Include context (previous and next line if available)
                    if i > 0 and lines[i - 1] not in error_lines:
                        error_lines.append(lines[i - 1])
                    error_lines.append(line)
                    if i < len(lines) - 1:
                        error_lines.append(lines[i + 1])
                    break

        # Deduplicate while preserving order
        seen = set()
        unique_errors = []
        for line in error_lines:
            if line not in seen:
                seen.add(line)
                unique_errors.append(line)

        return "\n".join(unique_errors[:30])  # Limit to 30 lines

    def latex_fixer_node(self, state: AgentState) -> AgentState:
        """LaTeX Fixer Agent: Fixes compilation errors"""
        logger.info("latex_fixer_node: Starting error fix")

        final_latex = state.get("final_latex", "")
        latex_errors = state.get("latex_errors", "")

        if not latex_errors:
            return state

        llm = self._get_llm(state, temperature=0.1)

        fixer_prompt = f"""You are a LaTeX expert. Fix the following LaTeX code that has compilation errors.

CURRENT LATEX CODE:
{final_latex}

COMPILATION ERRORS:
{latex_errors}

INSTRUCTIONS:
1. Analyze the errors carefully
2. Fix ALL issues in the LaTeX code
3. Common fixes:
   - Ensure all braces {{ }} are balanced
   - Fix undefined control sequences
   - Ensure proper package imports
   - Fix special character escaping (& # % $ _ {{ }})
   - Ensure document structure is correct
4. Output ONLY the corrected LaTeX code
5. Do NOT include any explanations
6. Do NOT wrap in markdown code blocks

Output the fixed LaTeX code:"""

        response = llm.invoke([{"role": "user", "content": fixer_prompt}])
        fixed_latex = self._extract_response_content(response)

        # Clean up any markdown
        if fixed_latex.startswith("```"):
            lines = fixed_latex.split("\n")
            if lines[0].startswith("```"):
                lines = lines[1:]
            if lines and lines[-1].strip() == "```":
                lines = lines[:-1]
            fixed_latex = "\n".join(lines)

        logger.info(f"latex_fixer_node: Fixed LaTeX, length: {len(fixed_latex)}")
        state["final_latex"] = fixed_latex
        state["latex_fixed"] = True  # Mark as fixed to prevent infinite loop

        return state

    def finalize_output_node(self, state: AgentState) -> AgentState:
        """Create the final output message with the cover letter"""
        logger.info("finalize_output_node: Creating final output")

        final_latex = state.get("final_latex", "")
        if not final_latex:
            raise ValueError("No final LaTeX available")

        # Build output message
        output_message = f"""I've generated your cover letter using our multi-agent system:

🔍 **Research Agent**: Searched the web for company information
🤖 **Content Agent**: Crafted persuasive body content based on your resume and job description
📄 **Formatter Agent**: Filled the LaTeX template with proper formatting
✅ **Validator**: Checked for LaTeX compilation errors

Here's your completed cover letter in LaTeX format:

/coverletter-begins
{final_latex}
/coverletter-ends

You can download this as a PDF or DOCX, or copy the LaTeX code directly."""

        messages = list(state.get("messages", []))
        messages.append(AIMessage(content=output_message))
        state["messages"] = messages
        state["cover_letter_generated"] = True

        logger.info("finalize_output_node: Complete")
        return state

    def run(self, state: AgentState) -> AgentState:
        """Run the agent with the given state"""
        logger.info(f"Agent run: Starting with {len(state['messages'])} messages")
        try:
            result = self.graph.invoke(state)
            logger.info("Agent run: Completed successfully")
            return result
        except Exception as e:
            logger.error(f"Agent run: Failed with error: {str(e)}")
            raise


# Create singleton instance
cover_letter_agent = CoverLetterAgent()
