# Research register

Every paper dolly's sources and documents cite, and the ones the family's research proposed for clone detection:
what became of each, and the evidence. `swift-ci research` checks this file (every citation needs an entry, every
entry the evidence its status needs, and each path and quoted text must exist; `repo:path` is another repository of
the family).

An **applied** entry names the code, a test against an independent oracle, a challenge (a bug planted in the code that
the test catches, with what it reported), a benchmark, and the production caller. **Rejected** gives the reason and
the measurement behind it; **not-applicable** why the problem does not arise; **open** what is missing.

## Exact clones: suffix and LCP arrays

### Nong, Zhang & Chan 2009, Two Efficient Algorithms for Linear Time Suffix Array Construction (SA-IS)

- status: applied
- applied: `Sources/DollyCore/Engine/SuffixArray.swift` "SA-IS"
- test: `Tests/DollyCoreTests/SAISDifferentialTests.swift` "Suffix array matches brute force over corpus-like alphabets"
- challenge: `Tests/DollyCoreTests/SAISDifferentialTests.swift` "Suffix array matches brute force": calling two LMS substrings equal when only one of them ends fails it, with the borrowed-construction and LCP tests, and crashes out of range.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "suffix array SA-IS 200k tokens"
- leveraged: `Sources/DollyCore/Engine/SuffixArrayCloneDetector.swift` "SuffixArray(borrowing: &tokens)"
- recommends: 200k tokens: 6.5 ms p50 against 48 ms for sorting the suffixes by comparison (7.4×). Conference version DCC 2009; journal IEEE Transactions on Computers 60(10), 2011 (doi 10.1109/TC.2010.188). The S/L types are bit-packed (`Sources/DollyCore/Engine/SuffixArray.swift` "1-bit-per-suffix"), as the reconciled plan's wave 8 proposed.

### Kärkkäinen, Manzini & Puglisi 2009, Permuted Longest-Common-Prefix Array (Φ)

- status: applied
- applied: `Sources/DollyCore/Engine/LCPArray.swift` "Kärkkäinen"
- test: `Tests/DollyCoreTests/SAISDifferentialTests.swift` "LCP array matches adjacent suffixes compared directly"
- challenge: `Tests/DollyCoreTests/SAISDifferentialTests.swift` "LCP array matches adjacent suffixes": keeping one more token of the previous match (if h > 1 instead of h > 0 before decrementing) fails it.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "suffix array + LCP (phi) 200k tokens"
- leveraged: `Sources/DollyCore/Engine/SuffixArrayCloneDetector.swift` "lcpArray.findRepeatGroups"
- recommends: replaces Kasai et al. 2001 (the graph-algorithm audit's reading) with text-order access; suffix array and LCP of 200k tokens in 7.3 ms p50, 0.8 ms over the suffix array alone.

### Grebnov 2021, libsais

- status: rejected
- reason: the bleeding-edge report proposed the libsais C kernel as 2–4× faster than Swift SA-IS. The Swift SA-IS builds 200k tokens in 6.5 ms, a small part of the end-to-end run, so a C dependency and its build in CAemiKernels would save milliseconds; not worth a second implementation to keep in step.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "suffix array SA-IS 200k tokens"

## Near-miss clones: candidates and verification

### Sajnani, Saini, Svajlenko, Roy & Lopes 2016, SourcererCC: Scaling Code Clone Detection to Big-Code

- status: applied
- applied: `Sources/DollyCore/Engine/PrefixIndex.swift` "SourcererCC"
- test: `Tests/DollyCoreTests/PrefixIndexTests.swift` "candidates are a superset of brute-force Jaccard >= 0.8 pairs"
- challenge: `Tests/DollyCoreTests/PrefixIndexTests.swift` "candidates are a superset": a position-filter bound one short fails it with 3 issues.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "candidates Jaccard 0.8, 3k sets, prefix filter"
- leveraged: `Sources/DollyCore/Engine/StructuralCloneDetector.swift` "PrefixIndexCandidateGenerator("
- recommends: 3,000 shingle sets at Jaccard 0.8: 19 ms p50 against 6,654 ms for exact Jaccard over all pairs (350×). Replaced LSH banding, whose recall depended on hash luck (`095123e`).

### Xiao, Wang, Lin & Yu 2008, Efficient Similarity Joins for Near Duplicate Detection (PPJoin+; ACM TODS 2011)

- status: applied
- applied: `Sources/DollyCore/Engine/PrefixIndex.swift` "PPJoin+ binary-search suffix filter"
- test: `Tests/DollyCoreTests/PrefixIndexTests.swift` "candidates are a superset of brute-force Jaccard >= 0.8 pairs"
- challenge: `Tests/DollyCoreTests/PrefixIndexTests.swift` "candidates are a superset": a suffix filter allowing one Hamming mismatch fewer than the bound fails it with 7 issues.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "candidates Jaccard 0.8, 3k sets, prefix filter"
- leveraged: `Sources/DollyCore/Engine/StructuralCloneDetector.swift` "PrefixIndexCandidateGenerator("
- recommends: WWW 2008; the journal version, which the source also cites, is ACM TODS 36(3), 2011.

### Wang, Li & Feng 2012, Can We Beat the Prefix Filtering? An Adaptive Framework for Similarity Join and Search (AdaptJoin)

- status: rejected
- reason: proposed with PPJoin+ by the bleeding-edge report. AdaptJoin picks a longer prefix per record to cut candidates on dense corpora; the prefix filter already answers 3,000 sets in 19 ms, and candidate verification is not where the time goes.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "candidates Jaccard 0.8, 3k sets, prefix filter"

### Nakagawa, Higo & Kusumoto 2021, NIL: Large-Scale Detection of Large-Variance Clones

- status: applied
- applied: `Sources/DollyCore/Engine/StructuralVerification.swift` "NIL"
- test: `Tests/DollyCoreTests/StructuralVerificationTests.swift` "sequence similarity is the LCS over the shorter length, on 500 random pairs"
- challenge: `Tests/DollyCoreTests/StructuralVerificationTests.swift` "on 500 random pairs": extending a match from the wrong diagonal of the LCS table fails it with 4 issues; the seven older tests of the suite all passed with that bug.
- benchmark: n/a: verification runs inside the structural stage, whose cost the end-to-end benchmark measures; it has no baseline of its own to beat (it adds precision, not speed).
- leveraged: `Sources/DollyCore/Engine/StructuralCloneDetector.swift` "StructuralVerification.sequenceSimilarity("

### Schleimer, Wilkerson & Aiken 2003, Winnowing: Local Algorithms for Document Fingerprinting

- status: applied
- applied: `Sources/DollyCore/Comparison/Winnowing.swift` "the minimum (the rightmost on a tie)"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "winnowing keeps the minimum of every window, as brute force does"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "winnowing keeps the minimum of every window": expiring a window's minimum one position late fails it with 212 issues. "a shared run of window plus gram minus one tokens always shares a fingerprint" checks the guarantee the candidates rely on.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "winnowing candidates"
- leveraged: `Sources/DollyCore/Comparison/FileSimilarityDetector.swift` "Winnowing.fingerprints("
- recommends: applied to `dolly compare`, which must not tile every pair of files: grams of half the minimum match and windows of the rest, so a shared run of `--minimum-match` tokens always leaves a shared fingerprint. Not used by `analyze`, where analyzerkit's survey proposed it as a low-memory pre-filter for corpora whose suffix array would not fit in RAM: the suffix array of 200k tokens builds in 6.5 ms with a bit-packed type array, and the 6.5 M-line corpus runs in memory, so there is no ceiling to relieve (`Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "suffix array SA-IS 200k tokens").

### Broder 1997, On the Resemblance and Containment of Documents (MinHash)

- status: rejected
- reason: MinHash with LSH banding was the candidate stage until `095123e` replaced it with the deterministic prefix filter (SourcererCC above), whose candidates are a proven superset of the exact pairs. The graph-algorithm audit then found an overflow in the dead MinHash code (UInt64 products of 61-bit values), and `fc7244d` deleted it.
- test: `Tests/DollyCoreTests/PrefixIndexTests.swift` "candidates are a superset of brute-force Jaccard >= 0.8 pairs"

### Li & König 2010, b-Bit Minwise Hashing

- status: not-applicable
- reason: shrinks MinHash signatures; dolly has none since MinHash was deleted (Broder 1997 above).

### Mitzenmacher, Pagh & Pham 2014, Efficient Estimation for High Similarities using Odd Sketches

- status: not-applicable
- reason: also a MinHash signature compression, cited by analyzerkit's survey; dolly has no signatures to compress.

## File comparison: `dolly compare`

### Wise 1993, Running Karp-Rabin Matching and Greedy String Tiling

- status: applied
- applied: `Sources/DollyCore/Comparison/GreedyStringTiling.swift` "Greedy string tiling (Wise 1993) with Karp-Rabin lookup"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "tiling equals Wise's published loop on 400 random pairs"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "tiling equals Wise's published loop": skipping a start whose left neighbours agree even when one of them is already tiled fails it with 77 issues.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "greedy string tiling 2 x 20k tokens"
- leveraged: `Sources/DollyCore/Comparison/FileSimilarityDetector.swift` "GreedyStringTiling.tiles("
- recommends: tile the longest common run of unmarked tokens first, then the next, down to a minimum match, finding runs through Karp-Rabin hashes of that length. A token belongs to one tile, so a reordered copy counts in full and a repeated block is not counted twice. dolly also extends a run only from its left end, so each diagonal is walked once a pass, and lets no gram found more than 64 times in one file seed a run (a table's rows would each be tried against every other, every pass): with their generated tables, the Aemi packages compare in 0.5 s instead of 27.7 s, with the same 42 pairs. The test holds the uncapped tiling to the published loop. Basser Department of Computer Science, University of Sydney, technical report 463.

### Prechelt, Malpohl & Philippsen 2002, Finding Plagiarisms among a Set of Programs with JPlag

- status: applied
- applied: `Sources/DollyCore/Comparison/FileComparison.swift` "JPlag's average similarity"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "a file inside a bigger one: maximum similarity 1, average below it"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "a file inside a bigger one": taking the smaller of the two shares as the maximum similarity fails it with 1 issue.
- benchmark: n/a: the two similarities are arithmetic over the tiled counts; the tiling is measured under Wise 1993 above.
- leveraged: `Sources/DollyCore/Comparison/FileSimilarityDetector.swift` "pair.similarity(by: options.metric)"
- recommends: compare token streams by greedy string tiling with a minimum match, and rank by the average similarity `2 × shared / (a + b)` or the maximum, `shared / min(a, b)`. JPlag's own Swift front end has a minimum match of 8 of its tokens, each a declaration or statement element; dolly's tokens are lexemes, and its default of 30 sits between that and Dolos' 39 (23-grams in windows of 17): on the Aemi packages, 15 reports 176 pairs, 30 reports 42, 50 reports 23. J.UCS 8(11). JPlag's later defences against deliberate obfuscation are under Sağlam 2024 below.

### Maertens et al. 2022, Dolos: Language-Agnostic Plagiarism Detection in Source Code

- status: applied
- applied: `Sources/DollyCore/Comparison/FileSimilarityDetector.swift` "Dolos' maximum"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "candidates hold every pair that tiling every pair keeps"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "candidates hold every pair": asking the fingerprint estimate of the larger file instead of the smaller fails it with 25 issues.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "every fingerprint-sharing pair"
- leveraged: `Sources/DollyCore/Analyzer.swift` "FileSimilarityDetector(options: options)"
- recommends: index every file's winnowed fingerprints, report the pairs that share them with their similarity, total overlap and longest fragment, and ignore a fingerprint found in more than a given number of files (`-m`) as template code. dolly keeps the index, the cap (100 files) and the longest fragment, and measures each candidate by tiling rather than by counting fingerprints. On the Aemi packages (1,907 files with generated ones, `Tests/DollyCoreTests/FileComparisonRecallTests.swift`), the defaults measure 605 of the 32,747 pairs that share a fingerprint, in 0.09 s against 1.6 s, and find all 42 pairs measuring all of them finds; the filter misses pairs whose only shared run is an idiom at lower floors (2 of 97 at average 0.3) and with the maximum metric (1 of 109 at 0.5, 19 of 235 at 0.3). Journal of Computer Assisted Learning 38(4).

### Khattab & Zaharia 2020, ColBERT: Efficient and Effective Passage Search via Contextualized Late Interaction over BERT

- status: applied
- applied: `Sources/DollyCore/Comparison/SemanticFileMatching.swift` "one vector per function"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "functions matched by embeddings count as shared in both files"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "functions matched by embeddings count as shared": counting a match in the left file only fails it with 2 issues.
- benchmark: n/a: the cost is the embedding, one inference per function, which `--semantic` already pays and measures ("end-to-end analyze --semantic (NLContextual)"); the matching reads the accepted neighbour pairs once.
- leveraged: `Sources/DollyCore/Analyzer.swift` "SemanticFileMatching.matches("
- recommends: late interaction: keep one vector per unit and match units across the two sides, instead of pooling each side into one vector. dolly keeps one vector per function, never one per file, and a function matches when a nearest neighbour (the HNSW index above) passes the `--semantic` gates. SIGIR 2020.

### Zhang, Kishore, Wu, Weinberger & Artzi 2020, BERTScore: Evaluating Text Generation with BERT

- status: applied
- applied: `Sources/DollyCore/Comparison/SemanticFileMatching.swift` "as BERTScore's recall is the share of"
- test: `Tests/DollyCoreTests/FileComparisonTests.swift` "functions matched by embeddings count as shared in both files"
- challenge: `Tests/DollyCoreTests/FileComparisonTests.swift` "functions matched by embeddings count as shared": counting a match in the left file only fails it with 2 issues, the right file's share staying at 0.
- benchmark: n/a: arithmetic over the matched token ranges.
- leveraged: `Sources/DollyCore/Comparison/FileSimilarityDetector.swift` "semantic: semantic[key] ?? []"
- recommends: score two texts by matching each token to its most similar counterpart, recall over one side and precision over the other, weighted by IDF. dolly weights each function by its tokens and counts it only when its match clears the gates, not by its soft cosine, so the semantic share adds to the tiled share in one unit, tokens, and two files' shares stay a recall each way. ICLR 2020.

### Sağlam, Brödel, Schmid & Hahner 2024, Detecting Automatic Software Plagiarism via Token Sequence Normalization

- status: not-applicable
- reason: JPlag's defence against automated obfuscation normalizes the token stream through a dependence graph, so inserted dead statements and reordered independent ones no longer break matches; the same group's subsequence match merging joins matches across small gaps. Both answer an author hiding a copy. `dolly compare` looks for duplication nobody hid: its copies drift by edits, which tiling at 30 tokens follows, and merging would count the tokens of every gap as shared. `--semantic` covers rewrites that keep the behaviour. ICSE 2024.

## Semantic clones: nearest neighbours

### Malkov & Yashunin 2016, Efficient and Robust Approximate Nearest Neighbor Search Using Hierarchical Navigable Small World Graphs (HNSW)

- status: applied
- applied: `Sources/DollyCore/Semantic/HNSWIndex.swift` "Malkov"
- test: `Tests/DollyCoreTests/SemanticAlgorithmTests.swift` "HNSW finds every clone pair semantic discovery keeps, and its recall rises to the exhaustive scan's with ef"
- challenge: `Tests/DollyCoreTests/SemanticAlgorithmTests.swift` "HNSW finds every clone pair": a layer search that stops early fails it with 3 issues, and a neighbour heuristic that keeps the farthest candidates with 2.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "nearest 200 queries k=10 over 10k x 128"
- leveraged: `Sources/DollyCore/Semantic/EmbeddingCloneDiscovery.swift` "HNSWIndex<Int>("
- recommends: 200 queries over 10k vectors of 128 dimensions: 6.2 ms p50 against 141 ms for the exhaustive scan (23×); build 2.07 s, 83 MB peak. Recall@10 at the default ef = 50 is 0.73 on uniform noise in 128 dimensions (1.0 at ef = 1000), but every pair at the default cosine 0.92 is found (19,550 of 19,550): the clones are close, which HNSW finds first. arXiv 2016; IEEE TPAMI 42(4), 2020.

### Gao & Long 2024, RaBitQ: Quantizing High-Dimensional Vectors with a Theoretical Error Bound for Approximate Nearest Neighbor Search

- status: rejected
- reason: proposed by the bleeding-edge report to quantize HNSW's vectors. Semantic discovery is opt-in, runs on a project's snippets (thousands, not millions), and searches 200 queries over 10,000 vectors in 6.2 ms with full-precision vectors at full pair recall; quantization would trade recall for memory dolly does not lack.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "nearest 200 queries k=10 over 10k x 128"

### Falleri, Morandat, Blanc, Martinez & Monperrus 2014, Fine-grained and Accurate Source Code Differencing (GumTree)

- status: rejected
- reason: proposed by the bleeding-edge report (GumTree 3.0) for AST-level clones. dolly finds near-miss clones over normalized token lanes with an order-sensitive LCS gate (NIL above); tree matching would add a quadratic AST alignment per candidate for type-3 clones the token pipeline already reports. No measured miss calls for it.
- test: `Tests/DollyCoreTests/StructuralVerificationTests.swift` "gapped but ordered: passes Jaccard and LCS — ACCEPTED"
