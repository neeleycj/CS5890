# CS 6890 – Secure Coding and Testing
## Final Exam: Research-Style Paper Template

This template uses the ACM CCS-style two-column `acmart` (`sigconf`) layout.
It is configured for a course paper, not for anonymous conference submission.

### Getting started

1. Upload this ZIP to Overleaf as a new project, or extract it locally.
2. Set `main-ccs.tex` as the main document and use pdfLaTeX.
3. Update the title, author name, and keywords in `main-ccs.tex`.
4. Write the paper in the files under `sections/`. Replace every `\guide{...}`
   instruction with your own research-style text. The guidance is visible in the
   initial compiled template; remove it entirely from your final paper.
5. Add your figures and cited sources as needed. Put BibTeX entries in
   `reference.bib`, cite them with `\cite{key}`, and uncomment the two
   bibliography lines in `main-ccs.tex` to generate References.
6. Compile the paper and check the PDF before submission.

### Paper structure

| Section | Purpose |
| --- | --- |
| Abstract | Problem, approach, results, and main conclusion |
| 1. Introduction | Context, motivation, objectives, and study contributions |
| 2. Background | Target software system and relevant security techniques |
| 3. Methodology | How static analysis, dynamic analysis, and fuzzing were applied |
| 4. Evaluation and Results | Existing milestone results and representative findings |
| 5. Discussion | Capabilities, limitations, complementarity, and lessons learned |
| 6. Conclusion | Main findings and security implications |
| References | Cited technical and research sources |

### Scope of the final exam

Use the existing course project and milestone results from static analysis,
dynamic analysis, and fuzzing. No additional experiments, implementation, or
novel analysis technique are required. Synthesize the results as a coherent
security investigation rather than concatenating milestone reports or providing
an installation tutorial. Report evidence accurately, including negative or
inconclusive results, and do not fabricate measurements or security findings.
The paper provides the foundation for the five-minute recorded presentation.

### Local compilation (optional)

With a LaTeX distribution containing `acmart`, the ACM BibTeX style, BibTeX, and
`latexmk`, run `make` (or `latexmk -pdf main-ccs.tex`). Run `make clean` to remove
build files. Overleaf does not require the Makefile.
