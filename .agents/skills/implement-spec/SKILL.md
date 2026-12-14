---
name: implement-spec
description: "Implement the result of /to-spec and /to-tickets in code."
disable-model-invocation: true
---

> **Repository override.** This file replaces the personal `~/.agents/skills/implement-spec/SKILL.md` for sessions in this repository: a project `.agents/skills` outranks the home directory (`~/.config/opencode/skills` and any `.opencode/skills` outrank this file). Base: the personal skill as of 2026-12-14 (2,835 bytes). Differences from the base, all measured on the `space-folder` run: step 2 skips exploration when the spec already links research notes and caps the notes; step 3 adds guards against a PR merged before its tickets are done; step 4 runs implementers in parallel only when their tickets touch disjoint files, has each one keep its plan in a file, and makes the expected duration of every child visible; step 5 limits what a merger verifies; step 7 hands the plan files to the fixer. When the personal skill changes, re-apply these differences on top of its new text.

You have been provided a spec. This spec should have tickets associated with it, describing how to implement the spec.

The issue tracker should have been provided to you. If not, tell the user to run `/setup-matt-pocock-skills`.

The goal is the entire spec implemented on a single **integration branch**, with every ticket resolved the way the issue tracker closes work.

The tickets are not a list of steps. They are a **task graph** with blocking relationships between them. This means there is always a **frontier** of tickets which are ready to be grabbed.

Start every subagent with a fresh context window.

Communication to and from subagents should be sparse. Communicate primarily through **context pointers**: to the spec, tickets, research notes, and previous commits. Don't duplicate information already available via pointers.

**Implementer subagents** should be run in the background where possible for maximum concurrency.

## Steps

1. Read the spec and tickets to understand the task graph.

2. (optional) Use an **exploration subagent** to conduct any exploration required by the tickets - relevant codebase files or external documentation — unless the spec's **Further Notes** already links research notes: then read those instead of exploring again, and only extend them with what the tickets need and the notes lack. Ensure the exploration subagent can save files - it should save its markdown notes in a directory outside the repo, accessible by all future subagents, and cap them at roughly 40 KB in total: every implementer reads all of them. Publish the notes as a comment on the spec issue (`docs/agents/issue-tracker.md` says how) and pass that comment's URL to the implementers as the pointer. This lets **implementer subagents** focus on implementation rather than exploration.

3. Create the integration branch. If the issue tracker closes work through PRs, or the user asks for one, open a draft PR after the first merge in step 5 (a branch with no commits ahead of main can't open one). Keep a `WIP` prefix in the PR title while tickets remain open, update the PR's progress checklist after every merge, and add the `Closes #…` keywords only in the final body update: a PR merged before its tickets are done must not close them.

4. Use a fresh **implementer subagent** for each ticket, each in its own worktree on its own branch. Launch implementers in parallel only when their tickets touch disjoint files; when the footprints overlap, or you cannot tell, run them serially, so that no implementer absorbs conflict resolution for another one's work landing mid-flight. Each implementer subagent:
   - confirms its worktree is based on the integration branch before starting, and resets onto it if not;
   - calls the Skill tool with `tdd` to build the ticket, under the repo's testing rules in `AGENTS.md`: the single red case while it is red, the plugin's full suite at checkpoints and before hand-off;
   - writes its implementation plan to an untracked file in its worktree instead of leaving it only in its reasoning, and names that path in its final report;
   - merges the integration branch tip into its own branch before reporting done

   After launching, tell the user how long each implementer is expected to take. Nothing else watches a background implementer: a hung provider request can stay silent for an hour, and the user is the one who notices an overdue child.

5. Once an **implementer subagent** completes, merge its work to the integration branch with a **merger subagent**. The merger verifies only what the merge can change: the suites of the plugins the branch touched, plus ShellCheck on the changed files. Run the full matrix once, at the final merge; CI covers it on every push.

6. If this changes the **frontier** of available tickets, kick off more **implementer subagents** to work on the new tickets. This allows for maximum concurrency.

7. Once all tickets are complete, call the Skill tool with `code-review` on the integration branch. Fix all issues raised by the code review in a single fresh **implementer subagent**, and hand it the implementers' plan files so that it does not plan the whole change again.

8. If a draft PR exists, mark it ready for review: drop the `WIP` prefix and make sure the final body carries the `Closes #…` keywords. Otherwise, resolve each ticket the way the issue tracker closes work, and report the integration branch.

9. Clean up all **implementer subagent** worktrees.
