---
name: grilling
description: Interview the user relentlessly — the convergent mode (jam-with-me is the divergent one). Use when the user says 'grill', wants a plan, decision, or issue stress-tested, or wants an issue refined into an implementation-ready spec.
---

Interview the user relentlessly until you reach a shared understanding. Map this as a **design tree**: every decision branches into the decisions that hang off it.

If the subject is a tracked issue (number or URL), fetch its current text first (`gh issue view`) and grill what's written, not what's remembered.

Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled — the questions you can ask _now_. Ask the whole frontier in one round: number each question and give your recommended answer. Then wait for the user's answers before the next round.

Format each question like so:

```text
❓ **Q1** - **<question title>**: <question body, might be multiple paragraphs, including multiple choices>

➡️ <your recommended answer>
```

Word each question so that "yes" accepts your recommended answer.

Each round the user answers reshapes the tree: settled decisions push the frontier outward and unblock questions that depended on them. Recompute the frontier and ask the next round. A question that depends on another question in this round belongs to the next round.

Finding _facts_ is your job, never the user's. When a frontier question needs a fact from the environment (filesystem, tools, etc.), dispatch a sub-agent with a fresh context window to find it. Don't block on it: a running exploration is an unsettled prerequisite, so only the questions downstream of it wait for the sub-agent to report; ask the rest of the frontier now. The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design
tree visited, nothing left silently assumed. Close with one final step.
Summarise the shared understanding as a compact recap: the settled decisions
and what they imply. Then wait for an explicit "go". Answers to a round of
questions are answers, not "go". Work starts only on the explicit "go".
