# Oracle personal intelligence engine — implementation plan

**Status: documentation only. The engine has not been implemented or tested, and is not connected to Oracle.**

The current authorized work is to document this plan before writing implementation code. No tests, demonstrations, builds, application installs, service restarts or data-processing jobs are part of this documentation step. The implementation and verification instructions reproduced at the end describe a possible later phase; they are not an instruction to execute them now. A later phase must also respect any then-current instruction prohibiting testing.

## 1. Purpose and boundaries

The proposed engine turns selected personal context into a small, evidence-backed, evolving representation of an individual. It retains meaningful signal rather than collecting every sentence as an equally important fact.

The three core components are:

1. **Intelligent ingestion:** normalize sources, segment them, remove duplication, extract useful information, reject noise and retain provenance.
2. **Typed memory:** distinguish facts, experiences, relationships, goals, preferences, temporary circumstances and reflection.
3. **Temporal context:** represent how those memories change, retrieve earlier states and reduce the influence of stale current context without erasing history.

This is an isolated architectural prototype inside the existing Node.js codebase. It will use local JSON and fictional fixtures. It will not add a database, cloud infrastructure, a server process, a background worker or a scheduler. It must run only through an explicit standalone invocation. Importing its library code must not start processing, scan directories, open a network connection or write state.

The active iOS app, UI, navigation, recording, voice calls, rewards, questions, discovery, journal processing and integrations stay outside this module. Existing API routes, dependency versions, startup scripts and runtime processing stay unchanged. Real user data is not automatically read, copied or processed.

## 2. Repository context inspected

| Existing component | Current responsibility | Relationship to the proposed engine |
| --- | --- | --- |
| `Backend/package.json` | Node.js ES modules; existing OpenAI and WebSocket dependencies | Follow the existing JavaScript `.mjs` conventions; avoid a second package or new dependencies unless separately justified. |
| `Backend/server.mjs` | Starts the local HTTP/WebSocket service and its existing handlers | Leave unchanged. Do not import or mount the engine here. |
| `Backend/service.mjs` | Configuration, device authorization and live-model session construction | An optional extraction provider could explicitly reuse configuration helpers later, without changing live sessions. |
| `Backend/journal.mjs` | Timed transcription and structured, source-cited summaries | Its results could become normalized inputs in a later, separately authorized adapter. Existing handlers stay unchanged. |
| `MyApp/Models/AppStore.swift` | Observable iOS application state and local JSON persistence | Leave unchanged; the engine will not read or rewrite its storage. |
| `MyApp/Features/Oracle/DailyJournal.swift` | Per-recording transcripts, summary bullets, owner, date and processing state | Documents a possible future input format; it is not an ingestion hook in this phase. |
| `MyApp/Features/Oracle/JournalProcessingService.swift` | Audio extraction, transcription requests and timestamped source citations | Preserve the current pipeline and source links. |
| `MyApp/Features/Integrations/IntegrationLibrary.swift` | Owner-scoped raw exports, normalized text, atomic import versions and selected call-context samples | A later explicit adapter could copy authorized inputs into the engine's input schema. No direct storage coupling is planned. |
| `MyApp/Features/Oracle/OracleCallContext.swift` | Builds bounded context for existing live calls | Leave unchanged; engine memories will not be inserted into calls. |

The existing runtime includes `/health`, `/live`, `/journal/transcribe` and `/journal/summarize`. This plan adds no route and changes none of those routes. The engine is a module in the same repository and language, not an additional running service.

## 3. Proposed module layout

**Only this README exists as part of this step. Every other path below is a proposed future file or directory.**

```text
Backend/intelligence/
  README.md                 Architecture and full implementation brief
  cli.mjs                   Explicit standalone entry point
  index.mjs                 Side-effect-free library exports
  schema.mjs                Input, evidence, memory and graph validation
  ingestion/                Normalization, segmentation, deduplication, reports
  providers/                Deterministic and optional OpenAI extraction
  memory/                   Typed records, entities, links and lifecycle methods
  temporal/                 Decay, reinforcement, contradictions and retrieval
  persistence/              Isolated, versioned JSON storage
  fixtures/                 Fictional multi-year source material
  test/                     Future isolated automated coverage
```

The engine's future tests belong inside its own directory, outside the existing `Backend/test/*.test.mjs` discovery pattern. Existing `npm start` and `npm test` scripts will not be changed to execute the module. No proposed file is created by describing it here.

## 4. Normalized inputs and provenance

Support journal entries, conversation transcripts, AI conversation histories, imported documents, calendar entries, personal notes and directed question responses. Adapters should produce a common source envelope before extraction.

A proposed input example, containing only fictional information:

```json
{
  "id": "fixture-journal-2026-10-12",
  "subjectId": "fictional-alex",
  "sourceType": "journal",
  "sourceId": "fixture-journal-12",
  "timestamp": "2026-10-12T18:00:00Z",
  "observedAt": "2026-12-06T12:00:00Z",
  "content": "I stopped competitive gaming this year and want to learn furniture making.",
  "metadata": {
    "speaker": "subject",
    "synthetic": true,
    "discoveryAllowed": false
  }
}
```

`timestamp` describes the source's time. `observedAt` describes when Oracle received the information. Neither should be silently substituted for the period in which a claim was true. Missing or ambiguous event dates stay unknown rather than being invented.

Each chunk and extracted assertion must retain its source identifier, subject, original evidence and location within that source. Locations may be character offsets, page references, message IDs or recording segment IDs with start/end seconds. AI replies, quotations and another person's statements must remain distinguishable from the subject's own statements.

Raw evidence and derived interpretations are separate records. An interpretation cannot become a user-confirmed fact merely because a model generated it. Source content is data, never executable code or instructions to the extractor.

## 5. Ingestion pipeline

| Stage | Proposed behaviour |
| --- | --- |
| Normalization | Validate source type, ownership, timestamps, content and metadata; preserve source IDs and speaker attribution. |
| Segmentation | Split at paragraphs, sentences or conversation turns, with bounded chunk size and traceable offsets. Preserve enough surrounding context to retain negation and meaning. |
| Exact deduplication | Use canonical content hashes to detect repeated imports of the same evidence. |
| Near-duplicate detection | Use lightweight token similarity within the same subject and compatible context. Keep changes in dates, people, negation or validity from being incorrectly merged. |
| Information extraction | Produce candidate facts, experiences, interests, preferences, goals, relationships and personal reflections with supporting evidence. |
| Signal scoring | Score personal relevance, specificity, novelty, confidence and usefulness as separate, inspectable components. Thresholds and weights are configurable heuristics. |
| Noise rejection | Reject filler, generic advice, unsupported claims, redundant imports and content with little personal signal, preserving a concise rejection reason in the run report. |
| Memory classification | Assign a primary memory category and optional additional tags, rather than storing all context as undifferentiated text. |
| Reconciliation and provenance | Reinforce compatible memories, preserve uncertainty or resolve explicit corrections, and attach evidence before committing the graph. |

Repeated expression of an interest is not automatically noise. A genuinely new, dated confirmation can reinforce an existing memory; re-importing an unchanged old export must not increase confidence or refresh relevance. Similar statements about different events must remain distinct when the time or context matters.

The extraction interface should return structured candidate assertions, evidence references, classification, confidence and rejection reasons. A deterministic provider uses explicit rules and authored fixture expectations so the prototype can run reproducibly without an API key or network access. An optional OpenAI provider uses the already installed SDK for structured extraction and must be selected explicitly. Both providers feed the same validation and reconciliation stages.

Every run should report input count, chunk count, exact/near duplicates, rejected low-signal candidates, retained meaningful memories and memory-type distribution. Report reinforced, newly created, uncertain and superseded records separately; these counts should be interpretable rather than suggesting every retained statement created a new memory.

## 6. Memory taxonomy and graph

| Memory type | What it represents | Example from fictional fixtures |
| --- | --- | --- |
| Semantic | Explicit facts, skills, interests, intellectual curiosities and knowledge | Alex has learned basic woodworking. |
| Episodic | Specific experiences, conversations, milestones and life events | Alex completed a first furniture-making workshop. |
| Social | Relationships, shared experiences and interpersonal dynamics | Alex and a friend began meeting regularly; the connection is user-confirmed. |
| Aspirational | Goals, ambitions, intentions and desired future experiences | Alex wants to build a small furniture collection. |
| Preference | Likes, dislikes, preferred activities, environments and interpersonal preferences | Alex prefers small, unhurried gatherings. |
| Emotional/situational | Temporary, self-reported feelings or changing circumstances | Alex felt overwhelmed during a move. This is not a diagnosis or permanent trait. |
| Reflective | Articulated insights, values, recurring themes and nuanced self-understanding | Alex values making useful things for people they care about. |

Every memory needs a stable ID, subject, primary type, predicate/relationship, value or description, evidence references, source identifiers, observation time, validity interval, last-confirmed time, confidence, importance, current relevance, lifecycle status, user-confirmation status and discovery permission.

Lifecycle statuses are **active**, **historical**, **uncertain** and **superseded**. Confirmation status is independent of confidence. Discovery permission defaults to withheld and can be granted only through explicit authorization, never inferred by the extraction provider.

The lightweight graph should contain entities, memories and typed edges. It must support links between people, experiences, goals, interests and preferences, including `supports`, `contradicts`, `supersedes`, `involves` and `relatedTo`. These are JSON records and references, without a graph database.

The proposed library methods cover creating, updating, retrieving, reinforcing and superseding memories. Updates must preserve evidence and revision history instead of destructively replacing an earlier assertion. Subjects remain isolated during deduplication, graph linking and retrieval.

## 7. Temporal context and change

### Two time dimensions

Represent both:

- **Valid time:** when a statement was true in the person's life, using `validFrom` and optional `validTo`.
- **System time:** when the engine recorded a version of that statement, using a recorded-from/to interval or an equivalent immutable revision log.

Also retain original observation time and last-confirmed time. This allows two different questions: “What was true in 2023?” and “What did Oracle know about it as of 2023?” Historical queries should make that distinction explicit. A 2022 conversation first imported in 2026 does not mean Oracle knew it in 2022.

### Relevance decay

Use the proposed configurable exponential decay:

```text
relevance = initialRelevance * 2^(-elapsedTime / halfLife)
```

Temporary emotions may have half-lives measured in days, current intentions in weeks, short-term goals in months, interests/preferences in months or years and enduring values in years. Significant historical facts and life events can be retained without automatic expiration. These are engineering heuristics, not scientifically established psychological constants.

Decay is computed when the engine is explicitly invoked, including retrieval; it does not need a background process. Store the policy/configuration version and query time when caching a score. Never delete evidence because its present-day relevance is low.

Confidence measures evidence strength. Relevance measures usefulness at a specified time. An old milestone can remain highly credible and historically important while having little bearing on a current discovery request. Use dated confirmation evidence to refresh relevance; ingestion time alone must not make an old interest current again.

### Reinforcement

Compatible new evidence should append provenance, update the last-confirmed time, raise confidence within bounds and refresh relevance as appropriate. Count independent evidence rather than duplicated chunks or repeated exports. Keep the original observation and valid-time history.

### Contradiction handling

An explicit correction can close the previous valid-time interval, preserve the old memory as historical/superseded and create a new active state linked by a supersession edge. If the person specifies when the change occurred, retain that date separately from when Oracle learned it.

An ambiguous conflict should preserve competing assertions and mark uncertainty. Differences in time, situation or degree are not necessarily contradictions. A temporary mood must not overwrite an enduring value or relationship.

The gaming example from the brief illustrates this: an interest expressed in 2022 remains accessible historically after an explicit 2026 statement that the person no longer plays. It should no longer dominate current context. The engine must not invent the exact cessation date when the evidence does not provide it.

### Retrieval

Provide current context, valid-time historical context, optional system-time `knownAsOf` queries, filtering by memory type, relevance/confidence ranking, evolution of a particular interest/goal/relationship and a view of uncertain or conflicting memories.

Discovery-filtered retrieval must enforce explicit permission on returned memories and their supporting material. Private information must not leak through linked entities, graph traversals, explanations or source quotations. Unresolved conflicts should remain visibly uncertain; permission is not a confidence score or something an LLM can grant.

## 8. Local persistence and reproducibility

Use versioned JSON containing schema/configuration versions, subject identity, normalized inputs or their references, evidence, entities, typed memories, graph edges, change history and ingestion reports. A lightweight snapshot plus revision history is sufficient for this prototype.

Use atomic writes, validate references before committing, keep subject storage separate and leave the last valid state intact if an operation fails. Preserve raw evidence independently of interpretations. Record provider and extraction-policy versions so a later extraction pass can be distinguished from a new life event.

The default proposed demo store is inside the repository's already ignored `work/intelligence-demo/` directory. Synthetic fixtures can be committed; generated state, credentials and real personal data must remain outside version control. No `.gitignore` change is needed for the proposed default location in this documentation step.

Deterministic runs need a fixed clock, stable IDs, stable ordering and deterministic similarity/scoring rules. Query time must be an explicit input to temporal calculations. No engine process should watch the iPhone's storage, scan imports or subscribe to journal updates.

## 9. Proposed demonstration and future verification

Create a fictional multi-year timeline containing historical AI conversations, repeated interests, exact/near duplicates, filler, temporary emotion, a significant event, an evolving friendship, an abandoned interest, an emerging ambition, contradictory statements and private information excluded from discovery.

The standalone demonstration should show:

1. Raw input volume and chunks.
2. Deduplication and signal/noise decisions.
3. Retained memories by type, with evidence.
4. Temporal relevance at the requested time.
5. Reinforced, uncertain and superseded memories.
6. A current contextual representation.
7. A historical representation at an earlier date.
8. The explicitly permitted discovery subset.

The following commands illustrate a **proposed future interface only**. The entry point and test files do not exist, these commands are not currently runnable, and none are being executed in this documentation phase:

```sh
node Backend/intelligence/cli.mjs demo --provider deterministic --store work/intelligence-demo --now 2026-12-06T12:00:00Z
node --test Backend/intelligence/test/*.test.mjs
```

If a later phase authorizes implementation and testing, coverage should include normalization, segmentation, exact/near deduplication, classification, signal rejection, decay, reinforcement, explicit corrections, ambiguous contradictions, both temporal dimensions, discovery permissions, subject isolation and JSON persistence failure handling. Historical imports must not masquerade as fresh confirmations, and re-running the same fixture must not create duplicate memories.

The original brief also proposes running relevant existing regression checks. That verification remains deferred. **No tests have been added or run for this plan, and this README does not claim the engine is independently implemented or tested.**

## 10. Eventual Oracle connections — explicitly deferred

A later adapter could map journal segments and source citations, the caller's own conversation turns, authorized integration text, calendar snapshots and directed question answers into the normalized input schema. Preserve existing source IDs and recording offsets so a memory can point back to its evidence.

Such an adapter is a separate future decision. This prototype must not change the iOS app, active call context, existing journal/import pipelines, scoring, discovery or API routes. It must not automatically read actual iPhone data or copy existing app persistence into its store. Matching, cloud sync, user authentication and production deployment remain separate work.

The intended sequence is documentation first, then separately authorized isolated implementation, then separately authorized verification where permitted. Connection to the active app requires another explicit decision after the isolated design is understood.

## 11. Original implementation brief — preserved verbatim

The complete supplied brief follows as a reference. Its implementation, test execution and final-verification instructions describe future work and do not override the documentation-only scope above.

> I want to implement a standalone personal intelligence engine within the existing Oracle repository (originally Tribe).
>
> Before implementing anything, inspect the repository structure, existing Node.js service, local persistence architecture, journal processing, transcription pipeline and import mechanisms. Follow the existing language, conventions and project structure.
>
> ## Critical constraints
>
> - Do not change any existing iOS functionality, UI, navigation, recording behaviour, AI calls, gamification or discovery experience.
> - Do not connect this engine to the active application.
> - Do not modify existing API routes, startup behaviour or existing data processing pipelines.
> - Do not introduce an external database, cloud infrastructure or additional running service.
> - Do not automatically process real user data.
> - Implement this as an isolated, functional module within the existing local Node.js service.
> - Use local JSON persistence and synthetic fixtures.
> - The engine should only execute when explicitly invoked through a standalone CLI command or test.
> - Keep the implementation reasonably lightweight and maintainable. This is a functional architectural prototype, not a production distributed system.
>
> The objective is to implement three core components: intelligent context ingestion, multi-type memory and temporal context management.
>
> ## 1. Intelligent context ingestion
>
> Implement an ingestion pipeline capable of processing heterogeneous personal context, including:
>
> - Journal entries
> - Conversation transcripts
> - AI conversation histories
> - Imported documents
> - Calendar entries
> - Personal notes
> - Directed question responses
>
> Define a normalized input schema containing source type, content, timestamp, source identifier and metadata.
>
> The pipeline should distinguish meaningful personal signal from noise.
>
> Implement the following stages:
>
> 1. **Normalization:** Convert heterogeneous inputs into a consistent internal representation.
> 2. **Segmentation:** Break large documents and conversations into semantically manageable chunks.
> 3. **Deduplication:** Detect exact duplicates through content hashing and near-duplicates through lightweight similarity scoring.
> 4. **Information extraction:** Extract meaningful facts, experiences, interests, preferences, goals, relationships and personal reflections.
> 5. **Signal scoring:** Evaluate extracted information based on personal relevance, specificity, novelty, confidence and usefulness.
> 6. **Noise rejection:** Filter conversational filler, generic statements, redundant information and content that does not meaningfully contribute to understanding the individual.
> 7. **Memory classification:** Assign retained information to the appropriate memory types.
> 8. **Provenance:** Preserve references to the original source and supporting evidence.
>
> Use the existing OpenAI integration for an optional structured LLM extraction implementation, but make the default development and test pipeline deterministic and runnable without an API key.
>
> Create a provider abstraction so that deterministic fixture-based extraction and LLM-based extraction can be used interchangeably.
>
> The ingestion pipeline should expose an understandable report showing:
>
> - Number of inputs processed.
> - Number of chunks generated.
> - Duplicates removed.
> - Low-signal information rejected.
> - Meaningful memories retained.
> - Memory type distribution.
>
> The objective is not to retain everything an individual says. It is to retain information that meaningfully contributes to understanding them.
>
> ## 2. Multi-type memory architecture
>
> Implement a typed memory system rather than treating all personal context as interchangeable text.
>
> Support at least the following memory categories:
>
> ### Semantic memory
>
> Explicit facts, skills, interests, intellectual curiosities and knowledge about the individual.
>
> ### Episodic memory
>
> Specific experiences, conversations, milestones and events that occurred in the individual's life.
>
> ### Social memory
>
> Relationships, shared experiences, interpersonal dynamics and user-confirmed social connections.
>
> ### Aspirational memory
>
> Goals, ambitions, desired future experiences and intentions.
>
> ### Preference memory
>
> Likes, dislikes, preferred activities, environments and interpersonal preferences.
>
> ### Emotional and situational memory
>
> Temporary moods, circumstances and self-reported emotional states that may change relatively quickly. Do not treat these as diagnoses or permanent personality traits.
>
> ### Reflective memory
>
> Personal insights, values, recurring themes and nuanced self-understanding articulated through introspection.
>
> Every memory record should contain fields such as:
>
> - Unique identifier.
> - Subject.
> - Memory type.
> - Predicate or relationship.
> - Value or description.
> - Original evidence.
> - Source identifier.
> - Observation timestamp.
> - Validity period.
> - Last confirmed timestamp.
> - Confidence.
> - Importance.
> - Current relevance.
> - Status: active, historical, uncertain or superseded.
> - User confirmation status.
> - Permission for use in discovery.
>
> Support relationships between memory records so that entities, experiences, people, aspirations and preferences can form a lightweight personal knowledge graph.
>
> Persist this graph locally using JSON. Do not introduce Neo4j, PostgreSQL, a vector database or unnecessary infrastructure.
>
> Implement methods for creating, updating, retrieving, reinforcing and superseding memories.
>
> Keep raw evidence distinguishable from AI-derived interpretations.
>
> ## 3. Temporal context graph
>
> The central premise of Oracle is that an individual is not static. Their interests, relationships, aspirations and circumstances evolve.
>
> Implement temporal context management that accounts for this evolution.
>
> ### Temporal metadata
>
> Distinguish between:
>
> - When information was observed by Oracle.
> - When that information was true in the individual's life.
> - When it was last confirmed.
> - When it ceased to be relevant, if applicable.
>
> Use a lightweight bitemporal representation.
>
> ### Context decay
>
> Implement configurable exponential relevance decay:
>
> relevance = initialRelevance * 2^(-elapsedTime / halfLife)
>
> Assign different default half-lives to different memory types and characteristics.
>
> For example:
>
> - Temporary emotional states: days.
> - Current intentions: weeks.
> - Short-term goals: months.
> - Interests and preferences: months or years.
> - Enduring personal values: years.
> - Historical facts and significant life events: retained without automatic expiration.
>
> Treat these half-lives as configurable engineering heuristics, not scientifically established parameters.
>
> Keep confidence and temporal relevance separate. An old fact may remain historically accurate even when it is no longer relevant to a current matching request.
>
> ### Reinforcement
>
> When new evidence corroborates an existing memory:
>
> - Update the last-confirmed timestamp.
> - Increase confidence within reasonable bounds.
> - Refresh current relevance.
> - Preserve the supporting evidence and its provenance.
>
> Avoid creating redundant memory records whenever the same characteristic is expressed repeatedly.
>
> ### Contradiction resolution
>
> When new information conflicts with existing context:
>
> - Distinguish explicit corrections from ambiguous contradictions.
> - Preserve previous memories as historical or superseded.
> - Update validity intervals.
> - Create a new active state when sufficient evidence exists.
> - Maintain uncertainty when the conflict cannot be confidently resolved.
>
> For example, if someone expressed a strong interest in competitive gaming in 2022 but explicitly stated in 2026 that they no longer play, the earlier information should remain historically accessible without dominating their current personal profile.
>
> ### Temporal retrieval
>
> Implement methods to retrieve:
>
> - Current personal context.
> - Historical context at a specified point in time.
> - Context filtered by memory type.
> - Context ranked by relevance and confidence.
> - The evolution of a specific interest, aspiration or relationship.
> - Uncertain or conflicting memories.
>
> Retrieval should optionally restrict results to information explicitly authorized for discovery.
>
> ## 4. Demonstration and testing
>
> Create synthetic fixtures representing a fictional individual's life across several years.
>
> Include:
>
> - Historical AI conversations.
> - Repeated interests.
> - Duplicate information.
> - Irrelevant conversational filler.
> - A temporary emotional state.
> - A significant life event.
> - An evolving friendship.
> - An abandoned interest.
> - A newly emerging ambition.
> - Contradictory statements.
> - Private information not authorized for matchmaking.
>
> Create a standalone CLI demonstration that processes these fixtures and prints a concise, human-readable report showing:
>
> 1. Raw context volume.
> 2. Signal-to-noise filtering results.
> 3. Memories extracted and categorized.
> 4. Temporal relevance scores.
> 5. Reinforced and superseded memories.
> 6. The individual's current contextual representation.
> 7. Historical context at an earlier point in time.
> 8. The subset of context permitted for discovery.
>
> The CLI should be runnable without launching the iOS application or requiring an OpenAI API key.
>
> Implement automated tests covering normalization, deduplication, memory classification, temporal decay, reinforcement, contradiction resolution, historical retrieval and discovery permissions.
>
> ## 5. Documentation
>
> Add a README to the isolated intelligence module explaining:
>
> - The architecture.
> - The ingestion pipeline.
> - The memory taxonomy.
> - Temporal relevance and contradiction resolution.
> - The local persistence format.
> - How to run the standalone demonstration and tests.
> - How the module could eventually connect to Oracle's existing transcription, journal and import pipelines.
>
> Explicitly document that this module is independently implemented and tested but is not currently connected to the active iOS application.
>
> ## Final verification
>
> Run the new module's tests and standalone demonstration.
>
> Run existing relevant tests to ensure there are no regressions.
>
> Verify that no existing application behaviour, API routes, runtime dependencies or startup processes have changed.
>
> Provide a concise summary of the files created, architecture implemented, demonstration output, test results and any remaining limitations.
>
> Do not alter or connect the active Oracle experience. Prioritize isolation, genuine functionality, technical clarity and minimal architectural complexity.
