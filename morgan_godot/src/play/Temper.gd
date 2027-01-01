## How the built-in player weighs things, in points. Other numbers make another player, who may win where one has lost:
## AutoPlayer.gd takes them from data/tempers.json.
extends RefCounted

## Worth of the figures: what their death counts.
var unit := 9.0
var foe_leader := 32.0
## How much each of his men adds to what the death of an enemy leader counts, as a share of a man's worth: they stand still
## when he falls.
var following := 0.0
var leader := 80.0
## A leader whose death is the defeat.
var precious := 130.0
## What nine LE lost count.
var wounds := 9.0
var leader_wounds := 14.0
## What the points of experience for a whole promotion are worth to a leader who still can be promoted, and how much of
## that is lost when somebody gets them who has reached the highest rank.
var learn := 300.0
var waste := 0.3
## How much more than a scratch it counts to bring back somebody who has few LE left; the higher, the sooner they
## withdraw and rest instead of fighting on.
var care := 2.0
## Not every enemy that can reach a figure attacks it: so much of their hardest blows counts, one from each open side.
var fear := 0.6
var leader_fear := 0.9
## How much the danger on the cell of a fight counts beside the fight itself.
var aftermath := 0.35
## How much both count at the least for a leader whose death is the defeat, however bold the others are.
var dread := 0.0
## A fight or spell has to be worth so much.
var enough := 1.5
## Somebody has to do so much better at the place of another to take it over.
var relief := 2.0
## What a point of magic costs.
var spell_cost := 0.7
## How many times as much it costs as long as the goal is a place that brings new enemies: the magic is kept for them.
var hoard := 1.0
## With fewer rounds to spare before the last one the player takes more risks.
var hurry := 12.0
## A group rests when its figures have lost so many LE on average and nobody can strike them.
var tired := 2.0
## A step (256 points of movement) towards the goal, for units and leaders.
var step_unit := 0.8
var step_leader := 1.1
## Who is not needed at the place the mission wants somebody to reach is in less of a hurry.
var escort := 1.0
## After so many rounds without a fight only one leader goes to the lever that opens the way; the others wait there.
var part := 5.0
## When new enemies come into sight and after every fight the groups stay together for so many rounds and let the enemies
## come, before they go on.
var wait := 0.0
## Whether the leaders stand together meanwhile, with the men in a ring round them (Huddle.gd): 1, or 0.
var huddle := 0.0
## While they wait for the enemies (`wait`) so many leaders, the weakest first, hide where the fewest men can close the place
## against everybody (Haven.gd), and the others stay near it; 0: nobody.
var haven := 0.0
## So many steps before a place that brings new enemies they do the same, and one man alone goes there; 0: all go on.
var brace := 0.0
## A leader does not run ahead of the others: what a step beyond their middle costs.
var alone := 0.3
## How much the men care to stand round a leader who is threatened, so that nobody can strike him.
var cover := 0.0
## What it costs a man to be where his leader cannot command him.
var out_of_command := 5.0
## The id of a leader who has to be kept out of harm whatever else has to wait, -1 for none.
var spared := -1.0
## The id of a leader who has to be promoted first: he gets more of the gold, and the others leave him the last blow. -1 for
## none.
var pupil := -1.0
## The rank he needs for the next mission: when this one cannot give it to him any more it is better begun again. 0: none.
var pupil_rank := 0.0
## The id of a leader who must not be promoted yet, because the enemies of a later mission will be as strong as he is: he and
## his men leave the last blow to others when it would raise him. -1 for none.
var modest := -1.0
## Whether those the mission wants at a place run there and nowhere else, whatever threatens them: 1, or 0.
var dash := 0.0
## How much one point more of attack or defence makes a man worth: the higher, the fewer and better men are hired.
var quality := 1.17
## The gold goes to the man who is worth most for it, one after the other, whoever leads him. Each man a leader has already
## makes the next one worth so many times as much: the higher, the more of them go to the leader who can hire the best.
var spread := 0.92
## The most gold the men may cost, 0: all there is. The rest is kept for the missions after this one; weak men can also be
## more of a burden than a help.
var budget := 0.0
## What a point of magic in every round is worth for each point that somebody can hold, beside a point of attack: whoever
## heals has none left after the first fights otherwise.
var spring := 0.6
## How much the steps towards the goal count that somebody does not make because he strikes a man whose leader has fallen.
var onward := 1.0
## Whether the last blow at an enemy leader, and the last cell beside him, are kept for whoever gains most by it: 1, or 0.
var last_blow := 1.0
## Whether nobody fears the answer of an enemy leader whom all who can strike him in this round are likely to fell together,
## and every blow at him counts as a part of his death: 1; or everybody reckons for himself: 0.
var joint := 0.0
## The id of the leader who had better wear a shield, -1 for none.
var shielded := -1.0
## With more than 0 the groups stay together on the way of the one who has to get somewhere: the others go a little ahead of
## him, or back when all pursuers are behind him, leaders only where their men can go, too, and nobody goes to a place that
## brings new enemies before all are there and well. So much a step costs him that takes him beyond their middle.
var together := 0.0
## So many steps the leaders whose death is the defeat stay behind the strongest group on the way to a place, as long as they
## cannot see that the rest of the way is clear; 0: they go with the others.
var vanguard := 0.0
## Who stays where he is while others have to get somewhere: 0: nobody; 1: the leaders whose death is the defeat; 2: all but
## the group with the strongest men, who goes along.
var stay := 0.0
## Whether every round without a fight makes them bolder, as pursuers they cannot beat want it: 1; or only those in which
## nobody gets on: 0.
var eager := 0.0
## How many steps longer the way to a place seems over a cell where slower enemies can strike nobody has to fight, for each
## of them: so far the groups go round them.
var detour := 0.0
## Whether those who are not needed at the goal go to the rescue of an ally whose death is the defeat, as soon as an enemy
## can strike him, and do not rest on the way: 1, or 0.
var rescue := 0.0
## Whether the others go to the leader with the strongest group instead of to a place enemies can strike on the way to: 1, or 0;
## 2: only those whose death is the defeat.
var flock := 0.0
## Whether the groups march as long as no enemy is near, whoever is foremost first (Column.is_marching): 1; or always keep
## their order of battle: 0.
var column := 1.0
## Whether the strongest group goes after the enemies in sight while the others stay where they are safe: 1, or 0.
var hunt := 0.0


## Numbers for a character that differs from another one: `times` says how many times as high some of its numbers are.
static func changed(numbers: Dictionary, times: Dictionary) -> Dictionary:
	var out := numbers.duplicate()
	var usual := new(numbers)
	for name: String in times:
		out[name] = float(usual.get(name)) * times[name]
	return out


## The usual numbers except for those given by name.
func _init(changed: Dictionary = {}) -> void:
	for name: String in changed:
		if name in self:
			set(name, float(changed[name]))
