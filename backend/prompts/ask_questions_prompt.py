from typing import List, Dict, Any, Optional


def get_ask_questions_prompt(
    resume_text: str, job_description: Optional[str], messages: List[Any]
) -> List[Dict[str, Any]]:
    """Generate the conversation prompt for asking clarifying questions to the user."""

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
    for msg in messages:
        if hasattr(msg, "content"):
            if msg.__class__.__name__ == "HumanMessage":
                conversation.append({"role": "user", "content": msg.content})
            elif msg.__class__.__name__ == "AIMessage":
                conversation.append({"role": "assistant", "content": msg.content})

    return conversation
