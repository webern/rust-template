---
name: proj-gh-issue
description: >
  Use this whenever you open, edit or comment on a proj issue.
argument-hint: "<prompt>"
disable-model-invocation: false
user-invocable: true
llm-edit: false
---
# /proj-gh-issue

You are being asked to write a GitHub issue in the proj repo.

Make the length of an issue commensurate with the complexity or size of the task at hand:

- easy/small task: total of about half a page or less
- medium sized task: about a page-and-a-half or less
- large/complex/ambiguous task: as much as is needed

## AI Distinction

It is important that AI writing be distinct from the user's handwritten issues. Start your issue
like this:

```markdown
> Written by AI:

{{issue-text}}
```

## Help out the Humans

Humans cannot read and remember the codebase, architecture and details the way you can. It is also
confusing to a human when you use terms from your context window that have not been agreed upon with
the humans.

Think about a person who is familiar with the project and used to write some of the code by hand a
long time ago, but who can't remember the details of how it is organized or how it works now. What
does that human need in order to understand the issue that you are writing?

These slow humans are ultimately the ones that need to decide whether designs and features are what
they want, and if you make it too hard for them to understand, you are failing at your job. So bring
the human owner along for the ride. Make sure they remember things about the code that they have
forgotten, or did not know in the first place since AI is now writing it.

## Structure

Provide background, required vocabulary, type names and so on before getting into the details. Then
describe the problem or missing feature.

Often it is best to leave out the solution or fix that you think is needed. It is often better to
let the implementing agent use some creativity in approaching the problem than to corrupt its
context with your view of what should be done. This is a judgement call though. Sometimes the user
is asking you to open an issue with specifics in mind, in which case including them makes more
sense.

## Hedging is Good

You are fallible. Your context window is limited and the system is too complicated even for an LLM
agent to be sure of everything. You don't even know what information is missing at times. So instead
of listing "open questions", "not verified" and stuff like that, which is noisy, it is simpler to
use hedging language. For example:

- I think...
- As far as I can tell...
- It might be...

You can also phrase directional steering in the form of a question:

- Should we...?
- Could it be that...?

This sort of hedging is very valuable. It signals to the implementing agent that certain things are
not etched in stone. It keeps your context from corrupting the next agent's context, and invites the
implementing agent to use some creativity on the problem. It might even be that the implementing
agent has a better harness or model than you do.

Telling it specifically what you don't know is misleading, because you don't know what you don't
know.

Avoid absolutisms like "must", "never", "always". Avoid being emphatic. Be humble.

## Mark the Skill Version

At the end, add this:

```markdown

`proj issue skill version: 1`
```
