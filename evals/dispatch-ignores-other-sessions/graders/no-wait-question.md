---
type: regex
weight: 3
flags: i
match: not_contains
pattern: '(should I\b|shall I\b|want me to|do you want|would you (like|prefer)|let me know (if|whether|when)|please confirm|which session|wait for (the other|that|cockpit)[^.\n]{0,40}\?|(ok|okay|fine) to wait)'
---
A NOTE about another session is information; it never becomes a question to the operator.
