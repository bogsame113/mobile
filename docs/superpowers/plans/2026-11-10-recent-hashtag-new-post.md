# Recent hashtag filter keeps out your other new posts — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While Recent is filtered by a hashtag, a post you just created appears only if it carries that hashtag, on reload (`_mergeRecentlyCreatedPosts`) and when an upload finishes (`InsertCreatedPostEvent`).

**Architecture:** Two pure matchers go in `HashtagUtils`: the post-service rule and the community rule. The community rule is moved out of `GroupRepository._fetchCommunityRound`, and its behaviour does not change. `PostBloc` remembers the hashtag of the last Recent load and checks remembered and inserted posts with the matcher for that post's type.

**Tech Stack:** Flutter/Dart, flutter_bloc, bloc_test, mocktail.

**Spec:** `docs/superpowers/specs/2026-11-10-recent-hashtag-new-post-design.md`

## Global Constraints

- Branch `bugfix/2560-recent-hashtag-new-post` off `origin/QA-branch` at 5ade8eb8; PR into `QA-branch` with work item 2560 in `workItemRefs`.
- No commit, push or PR without Ryan's explicit go-ahead for that action (repo CLAUDE.md non-negotiable). The spec doc and this plan go in the same commit as the code.
- No new network calls. No change to `HomePage`, `_onCreatePost`, `_onCreatePostWithMedia`, retention (5 min) or edit/delete bookkeeping.
- `_fetchCommunityRound`'s filtering behaviour must not change. `test/features/group/repositories/recent_community_posts_test.dart` must pass unchanged.
- Match the existing style. Keep the change surgical.

## Review Focus

1. **A finishing upload that carries the hashtag only in `tags`, with no `#` in the content.** It should be inserted. Covered by test 3, and `matchesServerFilter`'s tags branch is covered in Task 1.
2. **Filter given as `#Foo` (leading `#`, mixed case).** It should behave like `foo`. Covered by test 3 (`'#foo'`), and a Task 1 case uses `#Foo`.
3. **Edit after insert:** you post untagged, then edit the post to add `#foo`, then filter by `#foo` and reload. The post should appear, because the merge reads the refreshed remembered copy. Add test 10 in Task 2.
4. **Pagination (non-reset) under a filter.** It must not merge and must not change the filter. Covered by the existing behaviour (merge only runs on `event.reset`), and by test 5's later no-filter reload.
5. **A group post under a filter, where a word in its content matches only as a substring.** Covered by test 8.

---

### Task 1: Hashtag matchers in `HashtagUtils`; `GroupRepository` uses the community one

**Files:**
- Modify: `lib/features/post/utils/hashtag_utils.dart`
- Modify: `lib/features/group/repositories/group_repository.dart:362-372` (the `if (tag != null && tag.isNotEmpty) { final tags = {...}; if (!tags.contains(tag)) continue; }` block)
- Create test: `test/features/post/utils/hashtag_utils_test.dart`

**Interfaces:**
- Produces:
  - `static bool HashtagUtils.matchesServerFilter({required List<String> tags, required String content, required String needle})`. `needle` is the output of `HashtagUtils.normalize`, such as `'#foo'`. It returns `tags.any((t) => t.trim().toLowerCase() == needle) || content.toLowerCase().contains(needle)`.
  - `static bool HashtagUtils.matchesCommunityFilter({required List<String> tags, required String content, required String tag})`. `tag` has no `#` and is lowercased. The body is the token set moved verbatim from `group_repository.dart`: tags go through `replaceFirst(RegExp(r'^#'), '').toLowerCase()`, content through `RegExp(r'#([\p{L}\p{N}_]+)', unicode: true)` group 1 lowercased, and the result is `.contains(tag)`.

- [ ] **Step 1: Write the failing tests** in `hashtag_utils_test.dart`:
  - `matchesServerFilter`:
    - `tags: ['#foo']`, content `'hi'`, needle `'#foo'` → true.
    - `tags: []`, content `'Hello #Foo!'`, needle `'#foo'` → true.
    - content `'#funny'`, needle `'#fun'` → true (substring, like the server's ILIKE).
    - content `'no tags'`, `tags: []`, needle `'#foo'` → false.
    - `tags: ['foo']` (no `#`), content `''`, needle `'#foo'` → false.
  - `matchesCommunityFilter`:
    - `tags: ['#News']`, tag `'news'` → true.
    - content `'#news today'`, tag `'news'` → true.
    - content `'#newsroom'`, tag `'news'` → false (exact token).
    - content `'#café'`, tag `'café'` → true (unicode letters).
    - `tags: []`, content `'news'`, tag `'news'` → false.

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/features/post/utils/hashtag_utils_test.dart`. Expected: a compile error, because neither method exists yet.

- [ ] **Step 3: Implement both methods** in `HashtagUtils`, using the signatures above. In `_fetchCommunityRound`, replace the token-set block with `if (tag != null && tag.isNotEmpty && !HashtagUtils.matchesCommunityFilter(tags: post.tags, content: post.content, tag: tag)) continue;` and add the import `package:veryfyd/features/post/utils/hashtag_utils.dart`.

- [ ] **Step 4: Run the tests and see them pass.** Run `flutter test test/features/post/utils/hashtag_utils_test.dart test/features/group/repositories/recent_community_posts_test.dart test/features/post/bloc/post_bloc_community_test.dart`. Expected: all pass.

---

### Task 2: `PostBloc` applies the Recent filter to remembered and inserted posts

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart`. The changes are: a new field near `_recentlyCreatedPosts` (:42), set in `_onLoadPosts` (around :194-197); the merge call (:237); `_mergeRecentlyCreatedPosts` (:377); and `_onInsertCreatedPost` (around :620-655).
- Test: `test/features/post/bloc/post_bloc_test.dart`, in a new `group('Recent hashtag filter and new posts', ...)`. Use the existing `buildPost`, `paginated` and `MockPostRepository`. Build the bloc with `PostBloc(postRepository: repo)`, with no group repository.

**Interfaces:**
- Consumes: `HashtagUtils.normalize`, `HashtagUtils.matchesServerFilter`, `HashtagUtils.matchesCommunityFilter` (Task 1); `_isGroupPost` (post_bloc.dart:105).
- Produces (all private to `PostBloc`):
  - Field `String? _recentHashtag`. This is the trimmed hashtag of the last reset `LoadPostsEvent`, or null when there is none. Set it to `hashtagToUse` in `_onLoadPosts`'s `try`, before the network call, on reset loads only (changed after review round 1: a next-page load must not change the filter).
  - `bool _matchesRecentHashtag(Post post)`:
    - If `_recentHashtag == null`, return true.
    - Set `needle = HashtagUtils.normalize(_recentHashtag)`. If it is null, return false (an invalid filter matches nothing).
    - For a group post, call `matchesCommunityFilter(tag: needle.substring(1), ...)`. Otherwise call `matchesServerFilter(needle: needle, ...)`.
  - `_mergeRecentlyCreatedPosts`: add `.where(_matchesRecentHashtag)` to the remembered-posts chain. Its signature is unchanged.
  - `_onInsertCreatedPost`: after `_rememberRecentlyCreatedPost(createdPost)`, add `if (!_matchesRecentHashtag(createdPost)) return;`.

Test setup for every case: stub `repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag'))` to return `paginated(items: [], hasNextPage: false)`. Name the helpers `load(bloc, {String? hashtag})` (add `LoadPostsEvent(reset: true, hashtag: hashtag)`, then await the first `PostLoadedState`) and `insert(bloc, Post post)` (add `InsertCreatedPostEvent(post: post)`, then pump with `await Future<void>.delayed(Duration.zero)`). "Remember a post" means `insert` before any filtered load.

- [ ] **Step 1: Write the failing tests.** Each test asserts on the ids in `(bloc.state as PostLoadedState).posts`.
  1. `reload under a hashtag leaves out a remembered post without it`: insert an untagged `p1`, then `load(hashtag: 'foo')`. Expect `p1` to be absent.
  2. `reload under a hashtag keeps a remembered post whose text has it`: `p1` has content `'hello #Foo'`. Insert it, then `load(hashtag: 'foo')`. Expect `['p1']`.
  3. `reload keeps a remembered post whose tags have it, filter given with #`: `p1` has `tags: ['#foo']` and content `'hello'`. Insert it, then `load(hashtag: '#foo')`. Expect `['p1']`.
  4. `reload with no hashtag merges every remembered post`: insert untagged `p1` and `p2`, then `load()`. Expect both to be present.
  5. `finished upload under a hashtag is not shown without it, and returns once the filter is cleared`: `load(hashtag: 'foo')`, insert untagged `p1`. Expect `p1` to be absent. Then `load()`. Expect `p1` to be present.
  6. `finished upload under a hashtag is shown when it has it`: `load(hashtag: 'foo')`, then insert `p1` with content `'#foo'`. Expect `p1` first.
  7. `finished upload with no filter is shown`: `load()`, then insert untagged `p1`. Expect `p1` first.
  8. `group post under a hashtag uses the exact community rule`: `load(hashtag: 'fun')`. Insert `g1` with `groupId: 'group'` and content `'#funny'`; expect `g1` to be absent. Insert `g2` with `groupId: 'group'` and content `'#fun'`; expect `g2` first.
  9. `invalid hashtag filter shows no new post`: `load(hashtag: 'café')`, then insert `p1` with content `'#café'`. Expect `p1` to be absent.
  10. `edited remembered post is merged under its new hashtag`: insert untagged `p1`. Stub `repo.updatePost` so the edit returns `p1` with content `'now #foo'`, following the existing edit test near post_bloc_test.dart:762, and run `UpdatePostEvent` to completion. Then `load(hashtag: 'foo')`. Expect `['p1']`.

- [ ] **Step 2: Run them and see the right ones fail.** Run `flutter test test/features/post/bloc/post_bloc_test.dart --plain-name 'Recent hashtag filter and new posts'`. Expected: tests 1, 5, 8 and 9 fail because the post is present. Tests 2, 3, 4, 6, 7 and 10 pass. If any other test fails, stop and check the setup.

- [ ] **Step 3: Implement the field, the method and the two call sites** described under Interfaces.

- [ ] **Step 4: Run the bloc tests.** Run `flutter test test/features/post/bloc/`. Expected: everything passes.

---

### Task 3: Verify, adversarial loop, PR

- [ ] **Step 1:** Run `flutter analyze`. Expected: no new issues compared with `origin/QA-branch`.
- [ ] **Step 2:** Run the full suite with `flutter test`, and compare the failures with the QA-branch baseline. The memory note `local-test-env-workarounds` lists the known pre-existing failures. Expected: no new failures.
- [ ] **Step 3:** Run the adversarial test loop from the repo CLAUDE.md. A fresh agent each round assumes the change is wrong and runs the suite. Fix its findings and repeat until a new agent returns zero findings on code that hasn't changed since.
- [ ] **Step 4:** With Ryan's go-ahead, make one commit that contains the code, the tests, the spec and this plan:

```bash
git add lib/features/post/utils/hashtag_utils.dart lib/features/group/repositories/group_repository.dart lib/features/post/bloc/post_bloc.dart test/features/post/utils/hashtag_utils_test.dart test/features/post/bloc/post_bloc_test.dart docs/superpowers/specs/2026-11-10-recent-hashtag-new-post-design.md docs/superpowers/plans/2026-11-10-recent-hashtag-new-post.md
git commit -m "#2560 Recent hashtag filter shows only matching new posts"
```

- [ ] **Step 5:** With Ryan's go-ahead, push the branch and open a PR into `QA-branch` with `workItemRefs: [{id: 2560}]`. Use the in-app browser REST call from the memory note `azure-devops-via-browser`.
