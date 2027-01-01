# Scott's voice

Scott (2026-12-20) wants his blog posts and LinkedIn posts to read as if he wrote them, not as AI-generated. The announcer drafts them, so this file is how it writes. Read it before every draft, and read the samples at the end first: they are the best guide.

The stories are often about AI agents doing work, and that's fine to say plainly. What matters is that the *writing* sounds like a person telling a colleague what happened.

## The tone (since 2027)

Scott (2026-12-31) chose a new tone for every blog post and LinkedIn post from now on: "I like it better." The model is `content/blog/2027-01-01-adversarial-agents.md` and its LinkedIn post, `work/announcements/2027-01-01-adversarial-agents.md`. Read both in full before you write. The older approved posts still show his words and his honesty, but not the shape.

- **The point comes first.** Open with a plain claim the post backs up, in one or two sentences a reader can use. "If there's one mistake you can't afford, tell your AI agent to look for it. Don't count on the agent to guess." Then go straight to what happened, within the next paragraph or two.
- **Never claim more than the story shows.** The claim is his opinion from what happened to him, and the limits go further down the post, in plain words.
- **Short paragraphs, one to three sentences.** One idea each. A sentence that matters can stand alone. Four is for a story or a step that falls apart when it's split. `bin/voice-check` refuses a text that averages more than 2.7 sentences a paragraph.
- **Not a string of slogans.** No runs of one-word or three-word sentences, and no row of one-line paragraphs. The facts, numbers and examples stay, and so does everything in "What reads as AI-written".
- **End firmly.** Come back to the claim and give the reader one thing to do. "Find yours, write it as one question, and give it to an agent that's allowed to tell you no." No summary, and don't say the opening again in the same words.
- **How it felt comes from Scott.** A line about what went through his mind makes a post better, but never make one up. Ask him for it when you send the draft, with the exact spot it would go.
- **The summary has the same tone:** the claim, then what happened, then what the reader gets. The first lines of the post sit right under it, so they can't say the same thing in the same words.
- **LinkedIn too.** The topic line comes first, then the claim, then short paragraphs.

### What he likes in the posts he reads

Scott sent four posts by another engineer whose writing he likes (2026-12-31). Borrow these habits, never the sentences:

- **One idea, all the way through.** Name it in plain words near the top, use the same words for it each time, and come back to it at the end. If a section doesn't serve that idea, it belongs in another post.
- **A small true story right after the claim.** It works best when the obvious fix made things worse or hid the cause. Say what it looked like first, then what it turned out to be, and only when it really went that way.
- **Explain a hard idea with one everyday thing.** Pick something the reader already knows, such as money growing in savings or checking a locked door twice, and stay with that one comparison. Then go back to the real case. Skip it when plain words do the job.
- **Build it up in order.** Start with the simplest version, or how he did it before, and add one step at a time, saying what each step fixed and what it left.
- **Teach from what he does.** Name a thing, say what it is in one plain sentence, then show how he uses it: "Here's what I do today." When there's more than one good way, say that this one is his.
- **Hand over from one section to the next** with a few words that say why it comes next.
- **Make the last step small enough to take today.** The one thing to do at the end is a first step, not a plan.
- **Open a section with its point,** the way the post opens, and then show it.
- **Answer the reader who disagrees.** Once per post, say the fairest objection in a sentence and answer it, or admit it's right. No jabs at the people who hold it.
- **An opinion is his, and sounds like it.** "I think that was right." Use "I" for what he did and thinks, "you" for what the reader can do, and "we" only for people who were really there. An opinion he hasn't given is a question for him.

Don't borrow the rest of that style: one-word sentences in a row, "not this, but that" turns, a saying at the end of every section, telling the reader time is running out, big predictions, and claims about the industry without a source. His posts also keep what those leave out: real numbers, what didn't work, and something to copy.

## How Scott writes

- First person, plain words, contractions ("I didn't", "it's"). Write the way he'd explain it over coffee to another engineer.
- Specific beats general. Name the actual thing (the sign-up test, the admin chart, two hours) instead of a category ("a critical workflow").
- No dates in the wording (Scott, 2026-12-31): the only date on a post is the one it was published on. No "December 25", no "Christmas night", no "New Year's Eve", in the text, a picture, a title or the LinkedIn post. Write "late one night" or "a few days later", and keep how long things took ("24 minutes later"). `bin/voice-check` and `bin/linkedin-post check` refuse them. Posts from before 2027 keep theirs, so don't copy that from the samples.
- Uneven rhythm. Some sentences are short. Some run on a bit because that's how the thought came out. Don't make every paragraph the same length.
- Say what he did, what went wrong and what he'd do differently, without making it sound wise. A lesson is stated once, in his words, and then the post moves on.
- Credit the agents matter-of-factly ("my release-watcher agent rolled it back"), without hype and without hiding it.
- Leave a little roughness in: an aside, a small admission, a detail that isn't strictly needed but is true.

## One story, post after post

Scott (2026-12-21) wants the posts to build on each other. Start where the last post left off, the way he'd say "once compute was solved, the next problem was...", and don't re-explain what earlier posts covered. `series.md` has the order.

## What reads as AI-written (avoid)

`bin/linkedin-post check` and `spec/models/blog_post_spec.rb` refuse the worst of these (`script/agent_loop/ai_tells.rb`). The rest need judgment.

- Em dashes. Use a comma, a period or parentheses.
- Stock words: delve, tapestry, testament to, realm, seamless, robust, leverage, elevate, unlock, supercharge, harness, landscape, ever-evolving, paradigm, pivotal, meticulous, underscore.
- Stock phrases: "Here's the thing", "Let that sink in", "In today's...", "deep dive", "The result?", "The kicker", "It's not just X, it's Y", "Not only... but also", "In conclusion", "navigating the...". (A blog post title quoted whole is fine: Scott words his own titles.)
- The "X, not Y" closer used as a punchline ("a bug report, not a note"). Once in a long piece at most.
- Lists of exactly three adjectives or three parallel clauses. Real lists are whatever length they are.
- Every paragraph ending on a tidy one-line moral.
- LinkedIn: no labelled lines like "Product lesson:" / "Technical lesson:", no post made of one-sentence lines, no emoji bullets, no bold. At most one question at the end, and only one Scott would actually want answers to. Three hashtags, from the set in `settings.yml`.
- Openers that announce the post ("This is a short note about...", "Let's talk about..."). Start with the point. On LinkedIn a short topic line goes above it ("On load testing", Scott, 2026-12-31).

## Never mention

- Scott's employer, by name or abbreviation, or his day job (Scott, 2026-12-20).
- Running anything on a work computer. When a machine comes up, it's his own laptop.

## Check before showing Scott

1. `bin/voice-check <file>` measures the draft against the approved posts: contractions, "I", "you", real numbers, plain words, adverbs, exclamation marks and sentence length. It names what is off and by how much. CI runs it on every pull request, and `bin/linkedin-post` refuses to post a draft that fails.
2. Rewrite the sentence, not the count. A draft that passes because contractions were sprinkled in is worse than one that fails.
3. The blind read. The numbers can't hear a sentence, so someone who didn't write the draft reads it. The session running the skill starts one fresh general-purpose agent and gives it only the draft's text and two approved posts, with this question: "The first two texts are by the same person. Quote every sentence in the third that this person wouldn't write, and say why in a few words. If there are none, say none." For a blog post, also ask: "What could you do now that you couldn't before you read it, and where did you get lost?" If the answer is nothing, or only what Spot2Fish did, the post isn't teaching yet (Scott, 2026-12-26), so fix that first. Rewrite what it quotes and run step 1 again. Two rounds at most, then show Scott the draft and any sentence still in doubt.

If Scott's own wording fails the check, his wording is right and the check is wrong. Widen the measure in `script/agent_loop/voice.rb`, or add his post to `voice_reference.yml` if he says it sounds like him.

## Samples: the approved posts

Scott (2026-12-22) said the current posts are great, that it isn't clear AI made them, and that they're in his tone and voice. They are the standard. `voice_reference.yml` lists them, and only Scott adds to it.

What they have in common, with lines to listen to:

- The ones from before 2027 start in the middle of what happened, where the new ones start with the point. "The release was tiny: a new chart on an admin-only page."
- He nearly always contracts. "I didn't want to buy a bigger computer for a side project."
- A short sentence lands after a longer one. "The coding part had gotten fast. Everything around it hadn't."
- Numbers are exact and ordinary. "The fix shipped about an hour and a half after the bad release."
- He says what he got wrong, without a speech. "The same symptom was sitting in my notes as a flaky test from an earlier run, and I'd written it down instead of fixing it."
- He says what isn't solved. "That's a gap I know about." "The one I haven't fixed is Redis."
- Advice comes from what happened to him. Since 2026-12-26 he wants every blog post to teach something too, so show the reader how to do it next to the story, and don't preach.

The winter species post (2026-12-19) was written before this guide and isn't in the list. It fails the check.
