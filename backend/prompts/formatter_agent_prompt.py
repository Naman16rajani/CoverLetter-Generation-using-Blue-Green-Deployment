from typing import Optional


def get_formatter_agent_prompt(
    user_template: str,
    content_body: str,
    resume_text: str,
    current_date: str,
    job_description: Optional[str],
) -> str:
    """Generate the prompt for the formatter agent that fills LaTeX templates."""

    return f"""You are a LaTeX formatter agent. Fill in the template with the provided content.

TEMPLATE:
{user_template}

CONTENT TO INSERT:
{content_body}

USER DETAILS: {resume_text}
CURRENT DATE: {current_date}

JOB DESCRIPTION (extract company name and address if available):
{job_description}

INSTRUCTIONS:
1. Replace all the placeholders with the appropriate values
2. In place of body of cover letter, use \\coverletter-body
3. Ensure all LaTeX syntax is correct
4. Output ONLY the complete LaTeX code, no explanations
5. Do NOT wrap in markdown code blocks
Make sure to include the \\coverletter-body in the final LaTeX code and all instructions are followed.

Output the filled LaTeX template:"""
