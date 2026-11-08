"""Scan for literal secrets. Prints file:line and pattern name, never the value. Exit 1 on hits.
Usage: secretscan.py <repo> staged    -> added lines in the staged diff
       secretscan.py <repo> history   -> every added line in all commits (before a first push)"""
import re, subprocess, sys

PATS = {
    "private-key": r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
    "gitlab-token": r"\b(glpat|gldt|glptt|glrt)-[A-Za-z0-9_\-]{15,}",
    "github-token": r"\b(ghp|gho|ghs|ghu|github_pat)_[A-Za-z0-9_]{20,}",
    "sk-key": r"\bsk-(ant-|proj-)?[A-Za-z0-9_\-]{20,}",
    "aws-key": r"\bAKIA[0-9A-Z]{16}\b",
    "google-key": r"\bAIza[0-9A-Za-z_\-]{30,}",
    "jwt": r"\beyJ[A-Za-z0-9_\-]{15,}\.[A-Za-z0-9_\-]{15,}\.",
    "meta-token": r"\bEAA[A-Za-z0-9]{30,}",
    "slack": r"\bxox[abpr]-[A-Za-z0-9\-]{10,}",
    "url-credentials": r"[a-z]+://[^/\s:@'\"]+:[^/\s@'\"$<{]{6,}@",
    "assigned-secret": r"(?i)\b[\w-]*(secret|token|passw(or)?d|api[_-]?key|senha)[\w-]*\b\s*[=:]\s*[\"']?(?![\$\{<(]|os\.|conf|env|process|settings|None|null|true|false|args|your|change|example|xxx|placeholder)[A-Za-z0-9+/_\-\.]{16,}",
    "cpf": r"\b\d{3}\.\d{3}\.\d{3}-\d{2}\b",
}
PATS = {k: re.compile(v) for k, v in PATS.items()}

def main():
    repo, mode = sys.argv[1], sys.argv[2]
    args = ["diff", "--cached", "-U0"] if mode == "staged" else ["log", "-p", "-U0", "--all", "--format=commit %h"]
    out = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, errors="ignore").stdout
    f, line, hits, commit = "?", 0, [], ""
    for l in out.splitlines():
        if l.startswith("commit "): commit = l[7:]
        elif l.startswith("+++ "): f = l[6:] if l.startswith("+++ b/") else l[4:]
        elif l.startswith("@@"):
            m = re.search(r"\+(\d+)", l); line = int(m.group(1)) - 1 if m else 0
        elif l.startswith("+") and not l.startswith("+++"):
            line += 1
            for name, p in PATS.items():
                if p.search(l):
                    hits.append(f"{name:16} {commit + ' ' if commit else ''}{f}:{line}")
    for h in dict.fromkeys(hits): print(h)
    print(f"secretscan {mode}: {len(set(hits))} hits")
    return 1 if hits else 0

if __name__ == "__main__":
    sys.exit(main())
