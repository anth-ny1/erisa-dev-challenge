ERISA-Recovery Challenge Requirements

A small ai-enhanced CRM used by analysts to view, import, and edit claims sent to them by hospitals.

Systems:
- Sign in / account management system
    - DB should store properly secured account information like a contact(email), name, generated user ID, and password (hashed)
- Claim management system
    - should have a centralized, neat view of claims, with sorting and search methods.
    - should show claims that can/should be worked today first, in order
    - should allow analysts to expand claims for further information on them
        - the expanded claim page should include all the information in the overview, with an extended history/blame of comments, statuses etc. with dates
        - analysts should be able to edit claims from this page, changing statuses, adding or amending comments, and adding payment amounts. These should all be versioned and signed by the account that made the change
        - comments should indicate if they are sourced from a call/email etc. or just a new note
    - should include an ai-written narrative for the dashboard as a whole
        - should log narratives and only generate new ones as the dashboard changes, to minimize token usage
- Money Recovered dashboard
    - a more simple dashboard that shows money recovered
    - custom timeframe (this month by default)
    - over time (graphs)
    - by payer OR by hospital

How:
    - Written in Python
    - DB will be a local Postgres SQL database
    - React frontend
    - FastAPI backend
    - Hosted locally on a docker image
    - OpenAI Chat Completions API
    - Make, for easy setup

Guidelines:
    - it should be as easy/intuitive as possible such that a new analyst could use it without help
    - it has industry standard security and logging that a real app would have
    - prefer to use well-known libraries instead of in house solutions (it should look like a practical app, not just flexing programming skills)
    - it should have clear and concise comments describing the engine well enough for someone who doesn’t understand the language to understand what the code is doing
        - should NOT have overly verbose and too frequent comments (looking at you, claude)
