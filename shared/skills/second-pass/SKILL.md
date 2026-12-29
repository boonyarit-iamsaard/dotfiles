---
name: second-pass
description:
  Second pass over review findings, giving each one a checked verdict, a reason
  and an action. Use when code-review or any other review returns findings,
  before fixing or reporting them, or when the user asks for a 2nd pass.
---

# Second pass

A reviewer's finding is a claim, and so is your first reaction to it. Check
both, then report so the reader can agree or object to each verdict without
asking again.

1. **List** every finding from every reviewer, plus anything left unchecked.
   Split bundles such as "a few duplication notes" into single findings. Done
   when each reviewer's report is fully accounted for.
2. **Check** each finding at its source: read the code and its callers, and
   reproduce it when it is a behavior. "Minor", "it was already there" and "it
   matches existing code" are claims to check too.
3. **Decide** one verdict for each finding:
   - **Fix**: real, in scope, with one sensible answer. Make the fix and verify
     it before reporting. When the user asked only for proposals, propose it
     under **Yours to decide** instead.
   - **Leave**: not real, or the fix costs more than the problem.
   - **Yours**: the answer changes an approved look, the scope or how the
     product behaves, or it needs a person or a real device.
4. **Report** with the template below. Done when every finding from step 1 has
   its own row in exactly one group.

## Report

This report takes the place of the review skill's own summary. Open with the
count in each group, and correct any earlier claim that proved wrong. Then give
all three groups, writing "None" under an empty one. Number the rows once across
the groups, so the user can answer by number. Write each problem as what goes
wrong and for whom, in words that make sense without opening the code. Review is
the axis or reviewer that raised it, such as Standards or Spec.

```markdown
### Already fixed (<commit>)

| #   | Review | What was wrong and its effect | Why I fixed it | What changed | Proof |
| --- | ------ | ----------------------------- | -------------- | ------------ | ----- |

### Left as is

| #   | Review | Problem and its effect | Why I left it |
| --- | ------ | ---------------------- | ------------- |

### Yours to decide

| #   | Review | Problem and its effect | Options | My recommendation |
| --- | ------ | ---------------------- | ------- | ----------------- |
```

- **Proof** is the test, check or screenshot that shows the fix works, or "not
  verified".
- Start **What changed** with "User-visible:" when the fix changes what a user
  sees or does.
- **Why I left it** names the cost of the fix and the cost of the problem, or
  the evidence that the finding is not real.
