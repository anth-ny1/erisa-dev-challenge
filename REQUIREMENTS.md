ERISA-Recovery Challenge Requirements

A small ai-enhanced CRM used by analysts to view, import, and edit claims sent to them by hospitals.

Systems:
- Sign in / account management system
    - DB should store properly secured account information like a contact(email), name, generated user ID, and password (hashed)
    - consider shipping with an "admin account" which is the only account allowed to create accounts, or give other accounts admin status. This prevents misuse if hosted on a public site.
- CSV Importer 
    - new files arrive regularly and should be easily imported
    - should not create duplicate entries
    - data appears to come in two formats and payer names have stray spaces. We should clean up data and consider leveraging AI if it gets messier.
- Claim management system
    - should have a centralized, neat view of claims, with sorting and search methods.
    - should show claims that can/should be worked today first, in order
        - appeals MUST be filed within 180 days of the denial letter *being received*. The time left to work on an appeal should be indicated and emphasized
            - after deadline, the money still owed on the claim is most important
    - should allow analysts to expand claims for further information on them
        - the expanded claim page should include all the information in the overview, with an extended history/blame of comments, statuses etc. with dates
            - should also include an AI generated summary of the claim(s)
        - analysts should be able to edit claims from this page, changing statuses, adding or amending comments, and adding payment amounts. These should all be versioned and signed by the account that made the change
            - editing a status to "paid" should not be trusted, we should actually add up the real payments
            - reps are untrustworthy, and notes from reps shouldn't change status themselves. AI summaries should specify that "rep said" instead of stating directly
            - consider making the status of a claim automatically edited by ai, taking the above into account
        - comments should indicate if they are sourced from a call, email, chat, or just a note.
    - hospitals resend claims, so we should keep track of the groups
    - should include an ai-written narrative for the dashboard as a whole
        - should log narratives and only generate new ones as the dashboard changes, to minimize token usage
- Money Recovered dashboard
    - a more simple dashboard that shows money recovered
    - custom timeframe (this month by default)
    - over time (graphs)
    - by payer OR by hospital (both views available)

How:
    - DB will be a local Postgres SQL database
    - React (Typescript) frontend
    - FastAPI (Python) backend
    - Hosted locally on a docker image
    - OpenAI Chat Completions API
    - Make, for easy setup

Guidelines:
    - it should be as easy/intuitive as possible such that a new analyst could use it without help
    - it has industry standard security and logging that a real app would have
    - prefer to use well-known libraries instead of in house solutions (it should look like a practical app, not just flexing programming skills)
    - it should have clear and concise comments describing the engine well enough for someone who doesn’t understand the language to understand what the code is doing
        - should NOT have overly verbose and too frequent comments (looking at you, claude)
    - claim data is patient information and is therefore protected by HIPAA

Deliverables:
    - The code in an easy-to-run format
    - A DECICIONS.MD detailing the work process
    - A README.MD that helps someone get started with as few commands as possible