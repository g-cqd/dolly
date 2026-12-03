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

- status: rejected
- reason: proposed in analyzerkit's survey as a low-memory pre-filter for corpora whose suffix array would not fit in RAM. The suffix array of 200k tokens builds in 6.5 ms with a bit-packed type array, and the 6.5 M-line corpus runs in memory, so there is no ceiling to relieve.
- benchmark: `Benchmarks/Benchmarks/DollyBenchmarks/DollyBenchmarks.swift` "suffix array SA-IS 200k tokens"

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
