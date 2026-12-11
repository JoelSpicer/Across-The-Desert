extends Node

var event_pool: Array[NarrativeEvent] = []
var recent_events: Array[NarrativeEvent] = []
# How many events to remember. 
# 2 means an event can't repeat until at least 2 other things happen.
var max_history_size: int = 5
var current_event: NarrativeEvent
var is_showing_outcome: bool = false
var turns_since_crossroads: int = 0
const CROSSROADS_GUARANTEE_TURNS: int = 7

var event_directory_path: String = "res://Resource/Event/"
# Reference to the main UI to pass the event data
@onready var main_game_ui = get_parent()

func _ready():
	# Make sure you have added your .tres files to the event_pool array in the Inspector!
	_load_all_events()
	if event_pool.is_empty():
		push_error("Event pool is empty! Add NarrativeEvent resources in the inspector.")
		return

# ------------------------------------------------------------------------
# AUTOMATIC RESOURCE LOADING
# Scans the target folder and loads every NarrativeEvent it finds
# ------------------------------------------------------------------------
func _load_all_events():
	# Open the directory using Godot's file system access
	var dir = DirAccess.open(event_directory_path)
	
	if dir:
		# Begin checking the files inside the folder
		dir.list_dir_begin()
		var file_name = dir.get_next()
		
		# Loop through until we run out of files
		while file_name != "":
			# Ignore sub-folders and only look at files
			if not dir.current_is_dir():
				# EXPORT FIX: When you export a Godot game, .tres files are often 
				# renamed to .tres.remap. This cleans the string so it works in the final build!
				file_name = file_name.replace(".remap", "")
				
				# Ensure we are only grabbing our Resource files
				if file_name.ends_with(".tres"):
					# Construct the full path (e.g., "res://Resource/Event/event_bunker.tres")
					var resource_path = event_directory_path + file_name
					
					# Load the file and cast it as our custom NarrativeEvent class
					var loaded_event = load(resource_path) as NarrativeEvent
					
					# If the load was successful, add it to our active deck
					if loaded_event != null:
						event_pool.append(loaded_event)
						
			# Move to the next file in the folder
			file_name = dir.get_next()
			
		# Close the directory safely
		dir.list_dir_end()
		print("DEBUG: Successfully loaded ", event_pool.size(), " events from the folder.")
	else:
		print("ERROR: Could not access the event directory at ", event_directory_path)

func trigger_random_event():
	var valid_events: Array[NarrativeEvent] = []
	var current_tags = GameState.get_current_keywords()
	
	# ------------------------------------------------------------------------
	# 1. INITIAL FILTERING (Tags & Keywords)
	# ------------------------------------------------------------------------
	for event in event_pool:
		var is_valid = true
		
		# Check required keywords
		for req in event.required_keywords:
			if not current_tags.has(req.to_lower()):
				is_valid = false
				break
				
		# Check forbidden keywords
		if is_valid:
			for forb in event.forbidden_keywords:
				if current_tags.has(forb.to_lower()):
					is_valid = false
					break
		
		# If it passes, add to the valid pool
		if is_valid:
			valid_events.append(event)
			
	# Fallback to prevent crashes if the table is totally empty
	if valid_events.is_empty():
		print("ERROR: No valid events found for current tags!")
		return
		
	# Guaranteed crossroads pacing: after CROSSROADS_GUARANTEE_TURNS without a biome change,
	# force the next event from available crossroads events so players see all biomes.
	if turns_since_crossroads >= CROSSROADS_GUARANTEE_TURNS:
		var crossroads_events: Array[NarrativeEvent] = []
		for event in valid_events:
			if _is_crossroads_event(event):
				crossroads_events.append(event)
		if not crossroads_events.is_empty():
			valid_events = crossroads_events
		
	# ------------------------------------------------------------------------
	# 2. COOLDOWN FILTER (History Buffer)
	# ------------------------------------------------------------------------
	var filtered_events: Array[NarrativeEvent] = []
	for event in valid_events:
		# Only add the event if it IS NOT in our recent history memory
		if not event in recent_events:
			filtered_events.append(event)
			
	# Failsafe: If the pool is so small that the cooldown blocked everything,
	# we ignore the history buffer for this turn so the game doesn't crash.
	if filtered_events.is_empty():
		filtered_events = valid_events
		recent_events.clear()
		print("DEBUG: Event pool too small. Clearing history buffer.")
		
	# ------------------------------------------------------------------------
	# 3. CALCULATE WEIGHTS & ROLL
	# Note: We must calculate total_weight AFTER filtering out the recent events!
	# ------------------------------------------------------------------------
	var total_weight: int = 0
	for event in filtered_events:
		total_weight += max(event.event_weight, 0)
		
	if total_weight <= 0:
		current_event = filtered_events.pick_random()
	else:
		var roll = randi() % total_weight
		var current_weight = 0
		
		for event in filtered_events:
			current_weight += max(event.event_weight, 0)
			if roll < current_weight:
				current_event = event
				break
			
	# ------------------------------------------------------------------------
	# 4. UPDATE HISTORY MEMORY & CROSSROADS COUNTER
	# ------------------------------------------------------------------------
	if _is_crossroads_event(current_event):
		turns_since_crossroads = 0
	else:
		turns_since_crossroads += 1
		
	# Add the newly chosen event to the end of the memory list
	recent_events.append(current_event)
	
	# If the memory list gets too long, pop the oldest one off the front
	if recent_events.size() > max_history_size:
		recent_events.pop_front()
			
	# ------------------------------------------------------------------------
	# 5. EXECUTE
	# ------------------------------------------------------------------------
	# Send the chosen event to the UI
	get_parent().load_event(current_event)

func _is_crossroads_event(event: NarrativeEvent) -> bool:
	return event.choice_1_biome_change != "" or event.choice_2_biome_change != ""

func process_choice(choice_num: int):
	if is_showing_outcome or current_event == null:
		return
		
	# Initialize variables
	var water_cost = 0
	var gap_penalty = 0
	var grit_cost = 0
	var ammo_cost = 0
	var gun_cost = 0
	var food_cost = 0
	var item_reward = ""
	var required_item = ""
	var given_affliction = ""
	var cured_affliction = ""
	var biome_change = ""
	var settlement_name = ""
	var combat_enemy = "" # NEW: Holds the enemy name
	var chosen_text = ""
	var outcome_text = ""
	
	var before_water = GameState.water
	var before_grit = GameState.current_grit
	var before_ammo = GameState.ammo
	var before_gun = GameState.gun_condition
	var before_gap = GameState.gap_distance
	var before_food = GameState.food
	var before_afflictions = GameState.current_afflictions.duplicate()
	var before_biome = GameState.current_biome
	
	# 1. Grab values from the event
	if choice_num == 1:
		chosen_text = current_event.choice_1_text
		outcome_text = current_event.choice_1_outcome_text
		water_cost = current_event.choice_1_water_cost
		gap_penalty = current_event.choice_1_gap_penalty
		grit_cost = current_event.choice_1_grit_cost
		ammo_cost = current_event.choice_1_ammo_cost
		gun_cost = current_event.choice_1_gun_condition_cost
		food_cost = current_event.choice_1_food_cost
		item_reward = current_event.choice_1_item_reward
		required_item = current_event.choice_1_required_item
		given_affliction = current_event.choice_1_gives_affliction
		cured_affliction = current_event.choice_1_cures_affliction
		biome_change = current_event.choice_1_biome_change
		combat_enemy = current_event.choice_1_triggers_combat # NEW
		settlement_name = current_event.choice_1_opens_settlement
	elif choice_num == 2:
		chosen_text = current_event.choice_2_text
		outcome_text = current_event.choice_2_outcome_text
		water_cost = current_event.choice_2_water_cost
		gap_penalty = current_event.choice_2_gap_penalty
		grit_cost = current_event.choice_2_grit_cost
		ammo_cost = current_event.choice_2_ammo_cost
		gun_cost = current_event.choice_2_gun_condition_cost
		food_cost = current_event.choice_2_food_cost
		item_reward = current_event.choice_2_item_reward
		required_item = current_event.choice_2_required_item
		given_affliction = current_event.choice_2_gives_affliction
		cured_affliction = current_event.choice_2_cures_affliction
		biome_change = current_event.choice_2_biome_change
		combat_enemy = current_event.choice_2_triggers_combat # NEW
		settlement_name = current_event.choice_2_opens_settlement

	# Consume required consumable item if used
	var consumed_item = ""
	if required_item != "" and GameState.is_consumable_item(required_item):
		if GameState.remove_item(required_item):
			consumed_item = required_item

	# 2. Apply Time-of-Day Event Modifiers
	match GameState.time_index:
		1: # HIGH NOON
			# Strenuous actions in the midday sun cost double the water
			if water_cost < 0:
				water_cost *= 2
		3: # MIDNIGHT
			# The dark makes tasks terrifying (double grit) but easier to stay hidden (gap bonus)
			if water_cost < 0:
				water_cost = 0
			if grit_cost < 0:
				grit_cost *= 2
			gap_penalty -= 5
		0, 2: # MORNING & EVENING
			# Standard event costs apply during the temperate hours
			pass

	# 3. Apply stats
	GameState.modify_water(water_cost)
	GameState.modify_grit(grit_cost)
	GameState.modify_ammo(ammo_cost)
	GameState.modify_gun_condition(gun_cost)
	GameState.modify_gap(gap_penalty)
	GameState.modify_food(food_cost)
	
	# 4. Process Inventory, Afflictions, and Biome Changes
	GameState.add_item(item_reward)
	GameState.add_affliction(given_affliction)
	GameState.remove_affliction(cured_affliction)
	
	if biome_change != "":
		GameState.set_biome(biome_change)

	# 5. Check for death or boss encounter triggered by the choice
	if GameState.is_dead or GameState.gap_distance <= 0:
		return

	# 6. Check if this choice triggered combat
	if combat_enemy != "":
		# Tell the MainGame to open the combat screen and pass the enemy name
		get_parent().trigger_combat_encounter(combat_enemy)
		# Crucial: We return here so we DON'T advance time or pull the next event yet!
		return
	
	if settlement_name != "":
		get_parent().open_settlement_encounter(settlement_name)
		return

	# 7. If no combat/settlement, show the outcome beat before advancing time
	var summary_text = _build_outcome_summary(
		outcome_text if outcome_text != "" else chosen_text,
		before_water, before_grit, before_ammo, before_gun, before_gap, before_food,
		before_afflictions, before_biome, consumed_item, item_reward
	)
	is_showing_outcome = true
	main_game_ui.show_outcome(summary_text)

func continue_after_outcome():
	if not is_showing_outcome:
		return
	is_showing_outcome = false
	GameState.advance_time()
	if GameState.is_dead or GameState.gap_distance <= 0:
		return
	trigger_random_event()

func _format_item_name(item_id: String) -> String:
	if GameState.ITEM_DATABASE.has(item_id):
		return GameState.ITEM_DATABASE[item_id]["name"]
	return item_id

func _build_outcome_summary(
	headline: String,
	before_water: int, before_grit: int, before_ammo: int,
	before_gun: int, before_gap: int, before_food: int,
	before_afflictions: Array[String], before_biome: String,
	consumed_item: String, item_reward: String
) -> String:
	var changes: Array[String] = []
	
	var d_water = GameState.water - before_water
	if d_water != 0:
		changes.append("%+d Water" % d_water)
	var d_grit = GameState.current_grit - before_grit
	if d_grit != 0:
		changes.append("%+d Grit" % d_grit)
	var d_ammo = GameState.ammo - before_ammo
	if d_ammo != 0:
		changes.append("%+d Ammo" % d_ammo)
	var d_gun = GameState.gun_condition - before_gun
	if d_gun != 0:
		changes.append("%+d%% Gun" % d_gun)
	var d_food = GameState.food - before_food
	if d_food != 0:
		changes.append("%+d Food" % d_food)
	var d_gap = GameState.gap_distance - before_gap
	if d_gap < 0:
		changes.append("Closing in (%d Gap)" % d_gap)
	elif d_gap > 0:
		changes.append("He pulls ahead (+%d Gap)" % d_gap)
		
	if consumed_item != "":
		changes.append("Used: " + _format_item_name(consumed_item))
	if item_reward != "":
		changes.append("Found: " + _format_item_name(item_reward))
		
	for aff in GameState.current_afflictions:
		if not before_afflictions.has(aff):
			changes.append("Afflicted: " + aff.capitalize())
	for aff in before_afflictions:
		if not GameState.current_afflictions.has(aff):
			changes.append("Cured: " + aff.capitalize())
			
	if GameState.current_biome != before_biome:
		changes.append("Entered: " + GameState.current_biome.capitalize())
		
	if changes.is_empty():
		return headline + "\n\nYou move on without incident."
	return headline + "\n\n[ " + " | ".join(changes) + " ]"
