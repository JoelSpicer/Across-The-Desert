extends Node

# Starting Stat Defaults
const STARTING_GAP: int = 100
const STARTING_GRIT: int = 100
const STARTING_WATER: int = 25
const STARTING_AMMO: int = 12
const STARTING_GUN_CONDITION: int = 100
const STARTING_FOOD: int = 1
const STARTING_BIOME: String = "ruins"

# The Six Chambers
var gap_distance: int = STARTING_GAP
var max_grit: int = STARTING_GRIT
var current_grit: int = STARTING_GRIT
var water: int = STARTING_WATER
var ammo: int = STARTING_AMMO
var gun_condition: int = STARTING_GUN_CONDITION
var food: int = STARTING_FOOD

# State Flags
var loop_count: int = 0
var current_afflictions: Array[String] = []

const POSITIVE_AFFLICTIONS: Array[String] = ["haste", "lucky", "recovering", "pumped"]
const PHYSICAL_DEBUFFS: Array[String] = ["bleeding", "injured", "exhausted", "sick", "slow", "clumsy"]

const TIME_STATES = ["Morning", "High Noon", "Evening", "Midnight"]
var time_index: int = 0

var death_reason: String = "" # Stores the specific failure message
var is_dead: bool = false

var inventory: Array[String] = []

var current_biome: String = STARTING_BIOME

var available_biomes: Array[String] = ["dunes", "flats", "canyons", "ruins", "scrubland"]


signal stats_changed
signal player_died
signal boss_encounter_triggered

func modify_water(amount: int):
	water += amount
	
	# If water drops below 0, the player is dehydrated
	if water < 0:
		# Calculate exactly how much water they were missing
		var deficit = abs(water)
		water = 0 # Clamp it safely back to 0
		
		# Define the punishment: How much Grit does 1 missing Water cost?
		var dehydration_damage = deficit * 5 
		
		# Apply the damage using your existing grit function
		modify_grit(-dehydration_damage)
		
	stats_changed.emit()
	_check_death_states()

func modify_grit(amount: int):
	current_grit += amount
	current_grit = clamp(current_grit, 0, max_grit)
	stats_changed.emit()
	_check_death_states()

func modify_ammo(amount: int):
	ammo += amount
	if ammo < 0: ammo = 0
	stats_changed.emit()

func modify_gun_condition(amount: int):
	gun_condition += amount
	gun_condition = clamp(gun_condition, 0, 100)
	stats_changed.emit()

# ------------------------------------------------------------------------
# MODIFY GAP DISTANCE
# Adjusts the distance between you and the Man in Black.
# ------------------------------------------------------------------------
func modify_gap(amount: int):
	var was_above_zero = gap_distance > 0
	gap_distance += amount
	
	# If the gap drops to 0 or below, the player has caught up to the target.
	# We cap it at 0 and trigger the final boss fight instead of a standard event.
	if gap_distance <= 0:
		gap_distance = 0
		stats_changed.emit()
		if was_above_zero:
			boss_encounter_triggered.emit()
	else:
		stats_changed.emit()
		
	print("DEBUG: Gap is now ", gap_distance)

func _check_death_states():
	# Failsafe: If the player is already flagged as dead, stop immediately.
	# This prevents multiple death signals from firing at the exact same time.
	if is_dead:
		return
		
	if current_grit <= 0:
		is_dead = true
		if water <= 0:
			death_reason = "Your canteen ran dry. You withered under the relentless desert sun."
		else:
			death_reason = "Your spirit finally broke. You collapsed into the dust, unable to take another step."
		player_died.emit()

func trigger_combat_death(killer_name: String):
	if is_dead:
		return
	current_grit = 0
	is_dead = true
	death_reason = "You were killed by a " + killer_name + "."
	stats_changed.emit()
	player_died.emit()

func reset_run():
	is_dead = false
	death_reason = ""
	# Increase the loop count for meta-progression tracking
	loop_count += 1
	
	# Reset core stats back to default
	gap_distance = STARTING_GAP
	max_grit = STARTING_GRIT
	current_grit = max_grit
	water = STARTING_WATER
	ammo = STARTING_AMMO
	gun_condition = STARTING_GUN_CONDITION
	food = STARTING_FOOD
	time_index = 0
	current_biome = STARTING_BIOME
	inventory.clear()
	current_afflictions.clear()
	
	stats_changed.emit()

func advance_time():
	# 1. Rotate the clock forward (0 = Morning, 1 = High Noon, 2 = Evening, 3 = Midnight)
	time_index = (time_index + 1) % 4
	
	# 2. Establish the baseline cost for traveling between nodes
	var water_loss = 1
	var grit_loss = 1
	
	# 3. Apply Time-of-Day specific multipliers and status hazards
	match time_index:
		1: # HIGH NOON
			# Double the water loss due to extreme heat
			water_loss *= 2
			
			# 30% chance to gain heat exhaustion during peak day hours
			if randi() % 100 < 30:
				add_affliction("exhausted")
				
		3: # MIDNIGHT
			# Double the grit loss due to freezing temperatures and paranoia
			grit_loss *= 2
			
			# 20% chance to dirty your weapon while stumbling in the dark
			if randi() % 100 < 20:
				add_affliction("dirty")
				
	# 4. Apply the final calculated losses to the global stats
	modify_water(-water_loss)
	modify_grit(-grit_loss)
	
	# 5. Trigger the standard affliction loop (if active)
	process_afflictions()
	
	# 6. Broadcast the changes to the UI to trigger the visual flash
	stats_changed.emit()
	
	# 7. Check if the time/travel hazards just triggered a Game Over state
	_check_death_states()

func rest_in_place():
	# 1. Rotate the clock forward 
	time_index = (time_index + 1) % 4
	
	# 2. Minimal survival cost for sitting in the shade (no travel exhaustion)
	#modify_water(-2) 
	
	# 3. CRITICAL PENALTY: You stopped moving, but the Man in Black didn't.
	modify_gap(+15)
	
	# 4. Trigger afflictions and update UI
	process_afflictions()
	stats_changed.emit()
	_check_death_states()

func modify_food(amount: int):
	food += amount
	if food < 0: food = 0
	stats_changed.emit()
	
# --- NEW INVENTORY FUNCTIONS ---

func add_item(item_name: String):
	if item_name != "":
		inventory.append(item_name)
		stats_changed.emit()

func remove_item(item_name: String) -> bool:
	if inventory.has(item_name):
		inventory.erase(item_name)
		stats_changed.emit()
		return true
	return false

func has_item(item_name: String) -> bool:
	return inventory.has(item_name)

# --- AFFLICTION LOGIC ---

func add_affliction(affliction: String):
	# Using to_lower() sanitizes the input so "Bleeding" and "bleeding" are treated the same
	var clean_name = affliction.strip_edges().to_lower()
	if clean_name != "" and not current_afflictions.has(clean_name):
		current_afflictions.append(clean_name)
		stats_changed.emit()

func remove_affliction(affliction: String):
	var clean_name = affliction.strip_edges().to_lower()
	if clean_name != "" and current_afflictions.has(clean_name):
		current_afflictions.erase(clean_name)
		stats_changed.emit()

# --- NEW: THE STATUS SWITCHBOARD ---

# ------------------------------------------------------------------------
# AFFLICTION PROCESSING
# Called by EventManager every time the narrative clock advances
# ------------------------------------------------------------------------
func process_afflictions():
	# Loop through every active status effect currently on the player
	for affliction in current_afflictions:
		# Convert to lowercase so capitalization in the Inspector doesn't break the logic
		match affliction.to_lower():
			"bleeding", "injured":
				modify_grit(-1)
			"exhausted":
				modify_grit(-2)
			"sick":
				modify_water(-2)
				modify_grit(-1)
			"recovering":
				modify_grit(1)
			"slow":
				# Gap goes UP (The Man in Black gets further away)
				modify_gap(2) 
			"haste":
				# Gap goes DOWN (You gain ground on him)
				modify_gap(-2) 
			"dirty":
				# Gun degrades quickly while filled with sand
				modify_gun_condition(-2)
			"clumsy":
				# randi() % 2 generates either a 0 or a 1
				if randi() % 2 == 0:
					modify_water(-2) # Tripped and spilled water
				else:
					modify_ammo(-1)  # Dropped a bullet in the sand
			"lucky":
				if randi() % 2 == 0:
					modify_water(2)  # Found a clean cactus
				else:
					modify_ammo(1)   # Found a discarded shell

# ------------------------------------------------------------------------
# NEW: CLEAR ALL AFFLICTIONS
# Wipes the slate clean, removing both positive and negative status effects
# ------------------------------------------------------------------------
func clear_all_afflictions():
	if current_afflictions.is_empty():
		return
	current_afflictions.clear()
	stats_changed.emit()

func clear_physical_debuffs():
	var changed = false
	for debuff in PHYSICAL_DEBUFFS:
		if current_afflictions.has(debuff):
			current_afflictions.erase(debuff)
			changed = true
	if changed:
		stats_changed.emit()
# --- TAG GENERATOR ---

# --- NEW FUNCTION ---
func set_biome(new_biome: String):
	# Strip extra spaces and convert to lowercase so it perfectly matches our tags
	current_biome = new_biome.strip_edges().to_lower()
	# Tell the UI to update so the new biome name appears at the top of the screen
	stats_changed.emit()

# --- UPDATE EXISTING FUNCTION ---
func get_current_keywords() -> Array[String]:
	var keywords: Array[String] = []
	
	# 1. Add broad environmental tags for legacy events
	if time_index == 0 or time_index == 1:
		keywords.append("day")
	else:
		keywords.append("night")
		
	# 1b. Add highly specific time tags for granular event control
	match time_index:
		0: keywords.append("morning")
		1: keywords.append("noon")
		2: keywords.append("evening")
		3: keywords.append("midnight")
		
	# 2. Add the current biome tag!
	keywords.append(current_biome)
		
	# 3. Add current afflictions
	for affliction in current_afflictions:
		keywords.append(affliction.to_lower())
		
	# 4. Add inventory items
	for item in inventory:
		keywords.append(item.to_lower())
		
	return keywords

# ------------------------------------------------------------------------
# ITEM DATABASE
# Upgraded to a dictionary of dictionaries. 
# 'consumable: true' means it generates a "Use" button in the UI.
# 'consumable: false' means it sits passively as a Key Item.
# ------------------------------------------------------------------------
const ITEM_DATABASE = {
	"Bandage": {"name": "Sterile Bandage", "consumable": true},
	"Oil": {"name": "Tin of Gun Oil", "consumable": true},
	"Canteen": {"name": "Canteen Ration", "consumable": true},
	"Scrap": {"name": "Scrap Metal", "consumable": true},
	"Map": {"name": "Scavenger's Map", "consumable": true},
	"Stamina": {"name": "Stamina Ampoule", "consumable": true},
	"Creatine": {"name": "Creatine Powder", "consumable": true},
	"SnakeOil": {"name": "Snake Oil", "consumable": true},
	"Salts": {"name": "Smelling Salts", "consumable": true},
	
	# --- NEW KEY ITEMS ---
	"OldKey": {"name": "Rusted Old Key", "consumable": false},
	"BunkerCode": {"name": "Bunker Passcode", "consumable": false}
}


func is_consumable_item(item_id: String) -> bool:
	if ITEM_DATABASE.has(item_id):
		return ITEM_DATABASE[item_id]["consumable"]
	return false

# ------------------------------------------------------------------------
# INVENTORY CONSUMPTION LOGIC
# Triggered dynamically by the buttons generated in the Main Game HUD
# ------------------------------------------------------------------------
func consume_item(item_id: String):
	# 1. Verify the item actually exists in the player's inventory
	if not inventory.has(item_id):
		return
		
	# 2. Remove the item from the array (this only removes the first instance found)
	inventory.erase(item_id)
	
	# 3. Apply the specific mechanical effect based on the item's ID
	match item_id:
		"Bandage":
			# Bandages cure physical ailments and provide a slight comfort bonus
			remove_affliction("bleeding")
			remove_affliction("injured")
			modify_grit(10) 
			
		"Oil":
			# Instantly repairs weapon condition on the road
			modify_gun_condition(30)
			remove_affliction("dirty")
			
		"Canteen":
			# Emergency hydration burst (Replaces the old 'Water' item)
			modify_water(25)
			
		"Scrap":
			# Risky improvised repair on the road
			modify_gun_condition(15)
			# 50% chance to make the gun dirty due to poor materials
			if randi() % 100 < 50:
				add_affliction("dirty")
				
		"Map":
			# Gives you a tactical shortcut, reducing the distance to the target
			modify_gap(-10)
			
		# --- NEW SCAVENGED ITEMS ---
		
		"Stamina":
			# A massive, pure energy boost. Cures exhaustion immediately.
			modify_grit(35)
			remove_affliction("exhausted")
			remove_affliction("slow")
			
		"Salts":
			# A harsh shock to the system: wakes you up, but dehydrates you slightly.
			modify_grit(15)
			modify_water(-5)
			remove_affliction("clumsy")
			
		"SnakeOil":
			# A true desert gamble. 50% chance to be a miracle cure, 50% chance to poison you.
			if randi() % 100 < 50:
				modify_grit(20)
				remove_affliction("slow")
				remove_affliction("injured")
				remove_affliction("sick")
			else:
				modify_grit(-15)
				add_affliction("sick")
				add_affliction("slow")
					
		"Creatine":
			# Excellent for maintaining your resistance training program and arm development 
			# even out in the wastes. Costs water to mix, but grants a physical buff for brawling!
			modify_water(-10)
			modify_grit(10)
			add_affliction("pumped")
			
	# 4. Trigger the global UI refresh so the button disappears and stats update
	stats_changed.emit()
	
	# 5. Failsafe: Check if a negative consumable effect (like Snake Oil) just killed the player
	_check_death_states()
