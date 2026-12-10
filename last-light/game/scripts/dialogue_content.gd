## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): what NPCs say. Pure data.
## Lines come in variants (dialogue.gd's pick(): new ones first, then the same
## one for the same NPC); tags {name} (the NPC), {steward}, {captain},
## {place}, {settlers}, {soldiers} and {chief} are filled in by main.gd.
## Story-aware lines are keyed by 16A's chapter ids ("prologue", "ch1".."ch6",
## and "done" once the story is over), the faction lines by 16A's factions
## and how far the story has gone. New NPCs add their tables here and a
## builder in main.gd; the runner is the same.
extends RefCounted

# ---------- Settlers ----------

const SETTLER_FIRST := [
	"You're the one who keeps the fire. I'm {name}. I came because I saw your light from the hills.",
	"{name}. I lived in the caves after the watchtowers burned. A roof and a hearth again... thank you.",
	"They call me {name}. I didn't think anyone was left on this island who'd build instead of burn.",
]
const SETTLER_GREET := {
	"morning": ["Morning. The fields want hoeing before the sun's high.", "Up early? So am I. There's always work.", "Morning. I slept, for once."],
	"day": ["Busy day. What do you need?", "Mind the wheat as you walk; it's coming up nicely.", "Oh, it's you. Good."],
	"evening": ["Evening. Come sit by the fire a while.", "The light's going. Best keep close to the walls.", "Long day. Everyone's tired, but fed."],
	"night": ["Shouldn't you be inside? The wolves are about.", "Can't sleep either? I keep listening for them.", "Keep your voice down. The little ones are asleep."],
}
## What the village is like, by what's true now (main.gd picks the first that applies).
const VILLAGE := {
	"hungry": ["The stores are low. If the chests run empty, people will start to leave.", "We're eating thin. A smokehouse full of meat would cheer everyone up."],
	"winter": ["Nothing grows in this cold. We live off what's in the chests until spring.", "Winter's hard here. Keep the hearths fed and the walls mended."],
	"ripe": ["The wheat's golden. It wants reaping before it spoils.", "Fields are ready. Reap them and we'll have bread for days."],
	"unwalled": ["The wolves come right up to the cottages at night. Walls would help.", "Without walls we hear every howl. Could you raise some more?"],
	"crowded": ["We're getting crowded. Another cottage and more people could come.", "Every bed's taken. Build another cottage and others will follow your light."],
	"well": ["We're fed, we're warm, and the walls hold. I didn't think I'd say that again.", "It's good here. Better than the caves, better than anywhere since the Company left."],
}

# ---------- The steward (16A: your first settler) ----------

const STEWARD := {
	"prologue": ["I'll keep the stores and count the mouths. You keep us alive through the nights; that's all anyone can do yet."],
	"ch1": ["The old watchtower on the shore... my father kept watch there before it burned. If anything's left, I'd like to know.",
		"Watch fires and walls. That's how the Company did it, before. Torches on posts, a ring of wood."],
	"ch2": ["The wreckers. Everyone here lost someone to the rocks. Break them, and build a dock; ships might come again.",
		"They lure ships in with fires on the rocks. If you see a light where no harbour is, it's theirs."],
	"ch3": ["The lighthouse. If you light it again... people in the caves will see it. They'll come.",
		"The keeper kept that light every night for years. Nobody came. She kept it anyway."],
	"ch4": ["The keeper's ledger? She wrote everything down. If it names who's behind the wreckers, we have to know.",
		"A treasury for the ledger and our gold. And room for the people who'll come; there'll be more."],
	"ch5": ["Varrow. My mother would shut the door if anyone said that name. Take {captain} and break his captains.",
		"The Red Sail's captains hold the camps. Without them Varrow has nobody ashore."],
	"ch6": ["He's coming himself, isn't he? Then we hold. Every torch lit, every wall manned. We hold till dawn.",
		"Twenty days. Keep the light twenty days and it'll never go dark again. I believe that."],
	"done": ["The light holds. Ships will see it. You did this, keeper.", "People still come in from the hills, a few each week. They say they saw the light."],
}

# ---------- Soldiers ----------

const SOLDIER_GREET := [
	["Orders?", "Ready when you are.", "Sir.", "Standing by."],                                   # recruits
	["The men are steady. What do you need?", "Another day, another fight. I'm with you.", "Say the word."],   # veterans
	["We've seen worse than wolves. What's the plan?", "The company's yours. Where do we go?", "I'll keep them in line."],   # officers
]
const SOLDIER_HURT := ["I'm cut, but I'll stand.", "Bleeding a bit. Nothing a night's rest won't mend.", "Took a bite on the arm. I'll live."]
const SOLDIER_INSPIRED := ["With the centurion here, I'd face anything.", "The centurion's watching. Nobody breaks today."]
const SOLDIER_FARE := [
	["First weeks are the hardest. I'm learning.", "I've only stood in the line a few times. I'll get better."],
	["%d wolves and raiders down. I've stopped counting the bites.", "Seen enough to know a raider's feint. %d down so far."],
	["I've lost count. %d, maybe more. The men look to me now.", "%d down. I train the new ones when there's time."],
]
## Your captain (16A: your highest-ranked soldier), by chapter.
const CAPTAIN := {
	"prologue": ["Give me a barracks and a few good spears, and I'll give you a company."],
	"ch1": ["Walls first, then watch fires. A camp without a watch is a grave."],
	"ch2": ["Wreckers fight dirty, but they're not soldiers. Show them a shield wall and they'll run."],
	"ch3": ["Hold the lighthouse through one night? Then we post the archers high and keep the fire bright."],
	"ch4": ["A treasury draws raiders like flies. When it's full, they'll come for it. We'll be ready."],
	"ch5": ["Eight spears at least before we go after Varrow's captains. I'll have them drilled.",
		"His captains lead from the front. Take the captain, and the rest scatter."],
	"ch6": ["Every man on the walls tonight. If the Red Sail wants the light, they'll pay for every step.",
		"Torches round the walls, archers in the tower. Let them come."],
	"done": ["Quiet nights now. The men almost miss the fighting. Almost."],
}

# ---------- The factions (16A), by how far the story has gone ----------

## topic -> [[the chapter that must be over for it to be known ("prologue":
## always; "done": the whole story), lines]]: the furthest known is said.
## Settlers and soldiers share what's known.
const FACTION_TALK := {
	"keepers": [
		["prologue", ["The keepers kept the lighthouse. All gone now. They say the last of them was a woman named Ione."]],
		["ch3", ["You lit the keeper's light. Some of the old folk call you keeper now, did you know?"]],
		["ch4", ["Ione Marr's ledger. She wrote down every false fire she saw. Thirty years of it."]],
		["done", ["There's a keeper on Lantern Skerry again. That's you."]],
	],
	"red_sail": [
		["prologue", ["Wreckers. They light fires on the rocks so ships steer for them. Nobody says who leads them."]],
		["ch2", ["The wreckers sail under a red sail. You saw the cloth at their camp."]],
		["ch4", ["Hask Varrow. The ledger names him. Master of the Red Sail; he never comes ashore.",
			"His captains lead the camps. Break the captains and Varrow's got no hands on the island."]],
		["done", ["The Red Sail turned away. Maybe for good. I still watch the sea at night."]],
	],
	"company": [
		["prologue", ["The Island Company brought us here. Then the ships stopped coming. Nobody ever told us why."]],
		["ch4", ["The ledger says the last Company ship sailed out twenty years ago. It never came back."]],
	],
	"dark": [
		["prologue", ["Wolves. They hate fire. Keep the torches lit and stay near them after dark."]],
		["ch3", ["Since the light's been burning, the wolves keep further off. Or maybe I just feel safer."]],
	],
}
const FACTION_NAMES := {"keepers": "the Keepers", "red_sail": "the Red Sail", "company": "the Island Company", "dark": "the wolves and the dark"}

# ---------- Quests (12C), said around the quest's own offer ----------

const OFFER_INTRO := ["There is something, if you've the time.", "Since you ask... yes.", "I didn't want to ask, but..."]
const ACCEPTED := ["Thank you. Truly.", "I knew I could count on you.", "That's a weight off my mind."]
const DECLINED := ["Another time, then.", "I understand. You've a lot to carry.", "Maybe tomorrow."]
const WAITING := ["Any luck with it?", "No rush, but I haven't forgotten.", "Still waiting on that, when you can."]
const THANKS := ["You came back. Thank you.", "Just what we needed.", "I won't forget this."]
const REPORTED := ["So that's what happened. Thank you for telling me.", "Gone, then. At least I know.", "Better to know than to wonder."]
