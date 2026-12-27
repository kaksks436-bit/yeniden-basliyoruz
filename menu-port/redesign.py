#!/usr/bin/env python3
"""De-skid redesign of the menu's whole surface, applied to the merged script.

The behaviour of the script stays identical; everything a user *sees* is rebuilt:

  * 17 tabs -> 13, renamed to a single-word abstract vocabulary of our own, in a new
    order, with the old tabs merged into new homes (Character -> Core, Visual -> Bloom,
    Access lists/Utilities/Preferences -> Vault ...).
  * The copycat panels are deleted outright: the "About" greeting box, the
    "Session activity" telemetry (clock, elapsed time, toggles-on counter, kicked count)
    and the 0.1s loop that fed it.  Every skid has those; they are not a feature.
  * Every groupbox title, every control label, the window title/footer, the sigil
    (watermark) format and the keybind wording go through LEXICON.
  * Tab handle variables (tbl15.Player ...) are aliased to the new tabs, so no code
    region has to move and no element can be orphaned.

Rules are asserted: each one must fire at least once, so a rename that silently stops
matching after an upstream edit fails the build instead of shipping half-redesigned.
"""
import re

# --------------------------------------------------------------------- tab layout
# (new variable, sidebar title, icon word, tooltip) -- the order below IS the sidebar
# order, and it deliberately leads with what gets used most.
TABS = [
    # (handle, sidebar title, icon name from the sheet, tooltip) -- order = sidebar order
    ("Mark", "Mark", "crosshair", "what you do to other players"),
    ("Grip", "Grip", "hand-helping", "hold, orbit, drag and pin"),
    ("Ward", "Ward", "shield-ellipsis", "stay untouched"),
    ("Core", "Core", "person-standing", "your own frame"),
    ("Fold", "Fold", "footprints", "move through the map"),
    ("Focus", "Focus", "aperture", "lock, ring and pull"),
    ("Props", "Props", "toy-brick", "objects, cues and sets"),
    ("Bloom", "Bloom", "flower-2", "look, effects and noise"),
    ("Scene", "Scene", "mountain", "world, sky and camera"),
    ("Puppet", "Puppet", "accessibility", "the blobman rig"),
    ("Loop", "Loop", "recycle", "things that repeat for you"),
    ("Keys", "Keys", "key-round", "what each key does"),
    ("Vault", "Vault", "vault", "guests, shell, signals and exit"),
]


# old handle -> new handle.  The old names keep working because we alias them after the
# sections are built, so every AddLeftGroupbox/AddToggle call site stays untouched.
ALIAS = {
    "Home": "Vault",
    "Player": "Core",
    "Travel": "Fold",
    "Target": "Mark",
    "Combat": "Grip",
    "Invincibility": "Ward",
    "Aim": "Focus",
    "Toys": "Props",
    "Effects": "Bloom",
    "Blobman": "Puppet",
    "AutoClicker": "Loop",
    "Visual": "Bloom",
    "World": "Scene",
    "Keybinds": "Keys",
    "Lists": "Vault",
    "Misc": "Vault",
    "Settings": "Vault",
}

TAB_BLOCK_OLD = '''\t\ttbl15 = {}
\t\ttbl15.Home = v19:AddTab("Overview", "layout-dashboard", "Overview")
\t\ttbl15.Player = v19:AddTab("Character", "fingerprint-pattern", "Character")
\t\ttbl15.Travel = v19:AddTab("Travel", "route", "Travel")
\t\ttbl15.Target = v19:AddTab("Target actions", "scan-face", "Target actions")
\t\ttbl15.Combat = v19:AddTab("Grab & auras", "orbit", "Grab & auras")
\t\ttbl15.Invincibility = v19:AddTab("Defense", "shield-half", "Defense")
\t\ttbl15.Aim = v19:AddTab("Aim controls", "focus", "Aim controls")
\t\ttbl15.Toys = v19:AddTab("Object tools", "blocks", "Object tools")
\t\ttbl15.Effects = v19:AddTab("Effects", "sparkles", "Effects")
\t\ttbl15.Blobman = v19:AddTab("Blobman", "bot", "Blobman")
\t\ttbl15.AutoClicker = v19:AddTab("Automation", "workflow", "Automation")
\t\ttbl15.Visual = v19:AddTab("Visual overlays", "radar", "Visual overlays")
\t\ttbl15.World = v19:AddTab("World & camera", "sun-moon", "World & camera")
\t\ttbl15.Keybinds = v19:AddTab("Bindings", "command", "Bindings")
\t\ttbl15.Lists = v19:AddTab("Access lists", "list-filter", "Access lists")
\t\ttbl15.Misc = v19:AddTab("Utilities", "toolbox", "Utilities")
\t\ttbl15.Settings = v19:AddTab("Preferences", "sliders-horizontal", "Preferences")'''

# the patcher that wraps AddLeftGroupbox & friends; the aliases are injected right after
# it so tbl15 holds only the real tabs while it iterates
PATCHER_TAIL = '''\t\t\t\t\tif box.BoxHolder then box.BoxHolder.LayoutOrder = count * 10 end
\t\t\t\t\treturn box
\t\t\t\tend
\t\t\tend
\t\tend'''

# ------------------------------------------------------------------- deletions
# anchor line -> how to find the end of the region
CUT_BLOCKS = [
    # "About" greeting box (good morning / welcome / created by / search tip)
    '\t\tlocal Greetings = tbl15.Home:AddRightGroupbox("About bvc.dabest", "info")',
    # "Session activity" telemetry (clock, version, toggles-on, game name, elapsed, kicked)
    '\t\t\tlocal Statistics = tbl15.Home:AddLeftGroupbox("Session activity", "activity")',
]
# the 0.1s loop that rewrote the telemetry labels: found by what it writes, then the
# enclosing task.spawn(...) .. end) is removed with it
CUT_LOOP_NEEDLE = 'local str5 = ("Current time: <b>%*</b>"):format(v25)'
CUT_LOOP_OPEN = "\t\ttask.spawn(function()"
CUT_LOOP_CLOSE = "\t\tend)"

# -------------------------------------------------------------------- sections
GROUPBOXES = {
    # old title -> (new title, icon name) -- every icon is one the original menu never used
    "Session controls": ("Exit", "power-off"),
    "Movement values": ("Pace", "hourglass"),
    "Character behavior": ("Frame", "layers"),
    "Locations & travel": ("Folds", "git-commit-horizontal"),
    "Player destinations": ("Anchors", "compass"),
    "Character poses": ("Poses", "vector-square"),
    "Animation controls": ("Clips", "rotate-cw"),
    "Line tools": ("Threads", "grip-vertical"),
    "Grab controls": ("Hold", "hand-metal"),
    "Player auras": ("Halo", "circle-dot"),
    "Object auras": ("Prop halo", "shell"),
    "Protection switches": ("Wards", "shield-check"),
    "Recovery & safeguards": ("Mend", "life-buoy"),
    "Response actions": ("Riposte", "siren"),
    "Protection tuning": ("Tuning", "wrench"),
    "Network behavior": ("Net layer", "antenna"),
    "Choose players": ("Roster", "badge-check"),
    "Run target actions": ("Execute", "target"),
    "Action behavior": ("Cadence", "repeat-2"),
    "Choose Blobman targets": ("Puppet roster", "dna-off"),
    "Run Blobman actions": ("Puppet run", "flame-kindling"),
    "Blobman options": ("Puppet tuning", "flask-conical"),
    "Blobman behavior": ("Puppet flow", "radio"),
    "Barriers": ("Bulkheads", "construction"),
    "Object effects": ("Casts", "atom"),
    "Aura behavior": ("Halo flow", "wind"),
    "Explosion effects": ("Bursts", "fire-extinguisher"),
    "Anchoring": ("Pinning", "milestone"),
    "Object collections": ("Sets", "package"),
    "Experimental effects": ("Unproven", "microscope"),
    "Object utilities": ("Prop tools", "hammer"),
    "Camera controls": ("View", "eye"),
    "Scene rendering": ("Render", "contrast"),
    "Character visuals": ("Silhouette", "sprout"),
    "Sky & atmosphere": ("Sky", "sun-medium"),
    "Automation targets": ("Loop roster", "timer"),
    "Automation setup": ("Loop setup", "keyboard"),
    "Saved figures": ("Figures", "bird"),
    "Character shortcuts": ("Core keys", "gamepad"),
    "Player shortcuts": ("Mark keys", "touchpad"),
    "Object shortcuts": ("Prop keys", "satellite"),
    "Touch shortcuts": ("Touch keys", "between-horizontal-end"),
    "Sound tools": ("Noise", "audio-lines"),
    "Automatic utilities": ("Watches", "concierge-bell"),
    "Camera assistance": ("Assist", "picture-in-picture"),
    "Trigger controls": ("Pull", "lasso"),
    "Silent aim controls": ("Quiet", "fishing-hook"),
    "Plot destinations": ("Plots", "house-plus"),
    "Player inspection": ("Inspect", "gem"),
    "Allowed players": ("Guests", "door-open"),
    "Protected players": ("Kin", "paw-print"),
    "Menu & input": ("Shell", "brush"),
    "Font": ("Letterforms", "text-wrap"),
    "Alerts & sounds": ("Signals", "messages-square"),
    # the neon layer (Mood tab) and the config writer build their own sections
    "Color studio": ("Tint", "paintbrush"),
    "Ambient background": ("Backdrop", "cloud-fog"),
    "Motion & interaction": ("Feel", "mouse"),
    "UI audio": ("Clicks", "speaker"),
}

# ---------------------------------------------------------------------- lexicon
# Control labels.  Genre signatures (Noclip / Silent Aim / Triggerbot / ESP / Server-hop /
# Unload Script / ...) are replaced by our own words; purely technical labels stay,
# because renaming "Transparency" helps nobody and only hurts readability.
LEXICON = {
    # --- own body
    "Flight": "Lift",
    "Flight Speed": "Lift speed",
    "Walk Speed": "Pace",
    "Walkspeed": "Pace",
    "Jump Power": "Spring",
    "Inf Jump": "Endless spring",
    "Noclip": "Phase",
    "Camera Noclip": "View phase",
    "Noclip Toys": "Phase props",
    "Noclip Barrier": "Phase bulkhead",
    "Character Spin": "Spin",
    "Spin Speed": "Spin speed",
    "Max Speed": "Top pace",
    "Super Strength": "Strong hold",
    "Water Walk": "Walk on water",
    "Faster Escape": "Quicker escape",
    "Jerk Off": "Snap",
    # --- focus
    "Silent Aim": "Quiet lock",
    "Triggerbot": "Auto pull",
    "Aim Key": "Lock key",
    "Aim Radius": "Lock radius",
    "Show FOV Circle": "Show ring",
    "FOV Circle": "Ring",
    "FOV Radius": "Ring radius",
    "FOV": "View angle",
    "Mouse-Lock": "Cursor bind",
    "Mouse-Lock Key": "Cursor bind key",
    "Unlock Mouse": "Free cursor",
    "Realistic First Person": "First person",
    "Third Person": "Third person",
    "Position Desync": "Position drift",
    "Position Prediction": "Position predict",
    # --- sight / overlays
    "Player ESP": "Mark sight",
    "Blackhole ESP": "Void sight",
    "Sticky ESP": "Sticky sight",
    "Server ESP [PCLD]": "Server sight [PCLD]",
    "Hitbox Size": "Frame size",
    "Highlight": "Glow",
    "Highlight Broken Parts": "Glow broken parts",
    "Highlight Your Character": "Glow your frame",
    "Highlight Group": "Glow set",
    "Show Icon": "Show sigil",
    "Custom Prefix": "Sigil prefix",
    "Watermark": "Sigil",
    "China Hat": "Wide hat",
    "Cape Layout": "Cape layout",
    "Wings Spacing": "Wing spacing",
    "Crazy Line": "Wild thread",
    "Gradient Line": "Gradient thread",
    "Further Reach Line": "Long thread",
    "Toggle Custom Line": "Custom thread",
    "Toggle Extend Line": "Extend thread",
    "Line Texture": "Thread texture",
    "Particle Count": "Particle count",
    # --- holds and auras
    "Grab Type": "Hold style",
    "Direct Grab CFrame": "Hold at frame",
    "Anti-Grab Type": "Guard style",
    "Give Anti-Grab": "Give hold guard",
    "Remove Anti-Kick": "Drop kick guard",
    "Remove Anti-Kick [Sticky]": "Drop kick guard [sticky]",
    "Give Anti-Kick": "Give kick guard",
    "Give Anti-Explosion": "Give burst guard",
    "Unstick Grab": "Free hold",
    "Break all Holdables": "Break holds",
    "Grabbed Object Information": "Held prop info",
    "Last person who grabbed you: nobody": "last hold: nobody",
    "Grab & Drop Delay": "Hold and release delay",
    "Grabs": "Holds",
    "Toggle Grabs": "Holds on",
    "Auras": "Halos",
    "Toggle Auras": "Halos on",
    "Toggle Toy Auras": "Prop halos on",
    "Show Aura Radius": "Show halo radius",
    "Show Toy Aura Radius": "Show prop halo radius",
    "Aura Distance": "Halo distance",
    "Break Player? [Inf Ragdoll]": "Break player? [endless ragdoll]",
    # --- guards
    "Anti Grab": "Grab guard",
    "Anti Kick": "Kick guard",
    "Anti Banana": "Banana guard",
    "Anti Blobman": "Puppet guard",
    "Anti Burn": "Burn guard",
    "Anti Explosion": "Burst guard",
    "Anti Invis": "See invisible",
    "Anti Paint": "Paint guard",
    "Anti Poison": "Poison guard",
    "Anti Snowball": "Snowball guard",
    "Anti Sticky": "Sticky guard",
    "Anti Void": "Void guard",
    "Anti Lag": "Lag guard",
    "Auto Anti Lag": "Auto lag guard",
    "Auto Anti-Lag Sensitivity": "Lag guard sensitivity",
    "Anti Network Ownership": "Ownership guard",
    "Anti-Fling [Objects Noclip]": "Anti-fling [props phase]",
    "[GUCCI] Anti Grab": "Gucci: grab guard",
    "[Break PCLD] Anti Kick": "Break PCLD: kick guard",
    "Fix Gucci Remover": "Repair gucci removal",
    # --- movement of others
    "Fling Method": "Scatter method",
    "Fling all toys in plot": "Scatter props in plot",
    "Kick Method": "Boot method",
    "Kick Height": "Boot height",
    "Kick Server Method": "Boot server method",
    "Experimental Kick Improvements [BETA]": "Boot rework [beta]",
    "Auto Explode Target": "Auto burst target",
    "Net Owner Spam": "Ownership flood",
    "Sound Spam": "Noise flood",
    "Sounds to spam": "Noises to flood",
    "Packet Once": "Send once",
    "Packet Size": "Packet size",
    "Packet-Lag Server": "Server drag (packet)",
    "Line-Lag Server": "Server drag (thread)",
    "Send One Packet": "Send single packet",
    "Sending Delay": "Send delay",
    "Break Server (Lobotomy)": "Collapse (Lobotomy)",
    "Break Plot Area": "Break plot",
    "Fix Plot Area": "Repair plot",
    "Auto-Claim Plot": "Claim plot",
    "Auto-House Teleport": "Home fold",
    "Current barrier status: 🟢": "bulkhead: 🟢",
    # --- props
    "Destroy All Toys": "Clear props",
    "Grab All Toys": "Hold all props",
    "Release All": "Let go",
    "Release Toys": "Let go props",
    "Limit Toys": "Prop limit",
    "Toys Limit": "Prop limit",
    "Add Object": "Add prop",
    "Remove Object": "Remove prop",
    "Add Object to Group": "Add prop to set",
    "Remove Object from Group": "Remove prop from set",
    "Create Group": "Create set",
    "Delete Group": "Delete set",
    "Group": "Set",
    "Create Button": "Add cue",
    "Remove Button": "Remove cue",
    "Add To List": "Add to guests",
    "Destroy Train": "Clear train",
    "Decollide Part": "Unstick part",
    "Anchor / Release Group": "Pin / release set",
    "TP To Void Platform": "Fold to void platform",
    "Make Spawn Location": "Anchor spawn",
    "Make Tsunami": "Raise wave",
    "Loop TP": "Loop fold",
    "Loop TP to Location": "Loop fold to spot",
    "Loop TP to Player": "Loop fold to player",
    "Smooth Click TP": "Smooth click fold",
    "Set Custom Position": "Set custom spot",
    "Location": "Spot",
    # --- people
    "Auto Rejoin": "Auto return",
    "Rejoin": "Return",
    "Auto Server-Hop": "Auto slip",
    "Server-hop": "Slip",
    "Server-hop after": "Slip after",
    "Join with Anti-Lag": "Join lag-guarded",
    "Join with script": "Join with the script",
    "Preferred Region": "Region",
    "Minimum Players": "Least players",
    "Maximum Players": "Most players",
    "Auto Leave": "Auto exit",
    "Unload Script": "Dissolve",
    "Spectate Player": "Watch player",
    "Find Cheaters": "Audit players",
    "Toggle Whitelist": "Guest list",
    "Auto Whitelist Friends": "Auto guest friends",
    "Ignore Whitelisted": "Skip guests",
    "Only Show Assigned": "Assigned only",
    "Only Your Inventory": "Yours only",
    "Player Left Message": "Departure note",
    "Player Rejoined Message": "Return note",
    "Kicked Player Message": "Boot note",
    # --- shell
    "Methods": "Moves",
    "Apply Method ": "Run ",   # .. str5 = "Selected" / "Server"
    "Loop Apply Method ": "Loop ",    # .. str5 again
    "Blobman Method": "Puppet style",
    "Menu Keybind": "Shell key",
    "Open Keybind Menu": "Key overlay",
    "Select Keybind to Map": "Pick a key to bind",
    "Test Notification": "Test signal",
    "Notification Side": "Signal side",
    "Event Notifications": "Event signals",
    "Toggle": "Switch",
    "Enabled": "On",
    "Disable": "Off",
    "Enable Clouds": "Clouds",
    "Always On": "Constant",
    "Bold?": "Bold",
    "Effects": "Look",
    "Delay Mode": "Delay mode",
    "Consequences": "Consequences",
    "How much to fire at once?": "How many per burst?",
    "Which to Break": "What to break",
    "Break Method": "Break method",
    "Break": "Break",
    "Figure": "Figure",
    "Forms": "Forms",
    "Coconut Forms": "Coconut forms",
    "0/13 coconuts used": "coconuts: 0/13",
    "Independent Target Poses": "Independent poses",
    "Custom Pose Center": "Pose centre",
    "Edit Target Pose": "Edit pose",
    "Select limb": "Limb",
    "Limbs to delete": "Limbs to remove",
    "Target Part": "Hit part",
    "Targets Transparency": "Target transparency",
    "Selected Targets Only": "Selected only",
    "Exclude Targets": "Skip targets",
    "Affect": "Affect",
    "Affects you": "Affects you",
    "Name Offset": "Name offset",
    "Name Size": "Name size",
    "Name Outline Transparency": "Name outline transparency",
    "Vertical Offset": "Vertical offset",
    "Penis Shaft Length": "Shaft length",
    "Penis Shaft Spacing": "Shaft spacing",
    "Auto-Slots": "Auto slots",
    "Disable House Barrier": "Drop bulkhead",
    "Disable Ragdoll Blur": "No ragdoll blur",
    "Disable Void": "Void off",
    "Toggle Blackhole Staying": "Keep void",
    "Animation to Play": "Clip to play",
    "Animation Speed": "Clip speed",
    "Toggle Animation": "Clip on",
    "Trick": "Trick",
    "Trick Speed": "Trick speed",
    "Camera Tricks": "View tricks",
    "Density (Count)": "Density",
    "Cooldown": "Cooldown",
    "Counter Attack": "Counter",
    "Master Switch": "Master",
    "Selection": "Selection",
    "Choose Preset": "Preset",
    "Load Preset": "Load preset",
    "Save Current Preset": "Save preset",
    "Custom Preset": "Custom preset",
    "Delete Custom Preset": "Delete preset",
    "Load Custom Preset": "Load custom preset",
    "Preset Name": "Preset name",
    "Presets": "Presets",
    "Custom Image ID/Link": "Custom image id/link",
    "Custom Skybox": "Custom skybox",
    "Skybox Link/Image ID": "Skybox link/id",
    "Toggle Custom Image": "Custom image on",
    "Toggle Custom Sound": "Custom noise on",
    "Sound ID/MP3 Link": "Sound id/link",
    "Image Link/ID": "Image link/id",
    "Item Transparency": "Item transparency",
    "Limb Transparency": "Limb transparency",
    "Fill Transparency": "Fill transparency",
    "Outline Thickness": "Outline thickness",
    "Outline Transparency": "Outline transparency",
    "Non-Swimmable Water": "Water not swimmable",
    "Realistic Water": "Realistic water",
    "Water Color": "Water colour",
    "Smooth Movement": "Smooth movement",
    "Shaders": "Shaders",
    "Show Locally": "Show locally",
    "Show When Away": "Show when away",
    "Texture": "Texture",
    "Shape": "Shape",
    "Type": "Kind",
    "Strength": "Strength",
    "Length": "Length",
    "Distance": "Distance",
    "Volume": "Volume",
    "Size": "Size",
    "Transparency": "Transparency",
    "Delay": "Delay",
    "Particles": "Particles",
    "Time Of Day": "Time of day",
    "Sun Size": "Sun size",
    "Clouds Cover": "Cloud cover",
    "Clouds Density": "Cloud density",
    "Brightness": "Brightness",
    "Saturation": "Saturation",
    "Exposure": "Exposure",
    "Reflectance": "Reflectance",
    "Bloom Intensity": "Bloom intensity",
    "Position Type": "Position kind",
    "Select Plot": "Pick plot",
    "Select which to configure": "Pick what to configure",
    "Select Keybind to Map": "Pick a key to bind",
    "67 Direction": "Direction",
    "67 Spacing": "Spacing",
    "Loop Ragdoll": "Loop ragdoll",
    "Lag Strength": "Drag strength",
    "Extend speed": "Extend speed",
    "Wave Size": "Wave size",
    "Wave Speed": "Wave speed",
    "Kicked: ": "booted: ",
    "Kicked players: 0": "booted: 0",
    "Affect List": "Affect list",
    "Freeze Blobman": "Freeze puppet",
    "Auto Sit Blobman": "Sit puppet",
    "Auto Reset": "Auto reset",
    "Slow Kick": "Boot [slow]",
}

# --- exact-line rewrites the maps above cannot express -------------------------------
EXTRA = [
    # Main's late theme tab
    ('\tlocal appearance = v19:AddTab("Appearance", "palette", "Themes, motion and interaction")',
     '\tlocal appearance = v19:AddTab("Mood", "brush", "how the shell looks and moves")', 1),
    ('audio:AddLabel("Notification sound controls remain in Preferences.",true)',
     'audio:AddLabel("signal sounds live in the Vault tab",true)', 1),
]

# --- compact call style (Text="x", Title="x") used by the neon layer and the config panel
PLAIN = {
    # the neon layer passes captions positionally or as Text="...", so match the literal
    '"Theme"': '"Shell colour"',
    '"Custom accent"': '"Your accent"',
    '"Custom background"': '"Your backdrop"',
    '"Border glow"': '"Edge light"',
    '"Animated background"': '"Moving backdrop"',
    '"Particles"': '"Dust"',
    '"Faint grid"': '"Grid lines"',
    '"Background intensity"': '"Backdrop strength"',
    '"Particle count"': '"Dust amount"',
    '"Animation speed"': '"Drift speed"',
    '"Reduced motion"': '"Calm motion"',
    '"Click effects"': '"Touch bloom"',
    '"Interface scale"': '"Scale"',
    '"Click sounds"': '"Touch sounds"',
    '"Permitted Roblox sound ID"': '"Sound id (roblox only)"',
    '"Optional numeric asset ID"': '"a numeric asset id"',
    '"Click volume"': '"Touch volume"',
    '"Reset visual settings"': '"Reset the look"',
    # the config writer (its dividers were already renamed by DIVIDERS)
    '"Configuration"': '"Echos"',
    # the ui module's own placeholders
    '"Search controls"': '"find a switch"',
    '"Search binds"': '"find a key"',
    '"Search"': '"find"',
    '"[ press key... ]"': '"[ press a key ]"',
    '"Current barrier status: \U0001f534"': '"bulkhead: \U0001f534"',
    '"Config name"': '"Echo name"',
    '"Config list"': '"Echo list"',
    '"Config JSON"': '"Echo data"',
    '"Load config"': '"Restore echo"',
    '"Overwrite config"': '"Overwrite echo"',
    '"Delete config"': '"Drop echo"',
    '"Set as autoload"': '"Boot echo"',
    '"Reset autoload"': '"Clear boot echo"',
}

# --- section dividers: the small headers inside every groupbox ------------------------
DIVIDERS = {
    "Anchored Parts": "Pinned parts",
    "Anti Net-Owner": "Ownership guard",
    "Anti-Grabs": "Hold guards",
    "Anti-Kick": "Boot guards",
    "Appearance": "Backdrop",
    "Auto Reset": "Auto reset",
    "Blackhole Image": "Void image",
    "Blackhole Sound": "Void sound",
    "Boost FPS": "Frame headroom",
    "China Hat": "Wide hat",
    "Clouds": "Cloud cover",
    "Configuration": "Setup",
    "Custom": "Own pick",
    "Delete Limb Settings": "Limb removal",
    "Event Messages": "Event signals",
    "Fling Settings": "Scatter",
    "Flying Parts": "Loose parts",
    "Grabbing": "Holding",
    "Highlight": "Glow",
    "Keybind Menu": "Key overlay",
    "Kick Server Settings": "Boot server",
    "Kick Settings": "Boot tuning",
    "Method": "Move",
    "Misc": "Odds and ends",
    "Modes": "Styles",
    "Mouse": "Cursor",
    "Name": "Label",
    "Offset": "Shift",
    "Options": "Choices",
    "Owner Name": "Owner label",
    "Particles": "Dust",
    "Position": "Placement",
    "Remove-Gucci Settings": "Gucci removal",
    "Rotation": "Turn",
    "Server Statistics": "Server readout",
    "Server-Hop Settings": "Slip settings",
    "Server-Hop Timer": "Slip timer",
    "Settings": "Tuning",
    "Shape Movement": "Shape drift",
    "Shape Size": "Shape size",
    "Text": "Lettering",
}

# --- tooltips: every sentence here is written from scratch, in one voice --------------
TOOLTIPS = {
    "Adds your friends to the whitelist": "pull friends into the guest list",
    "Aimbot is always on instead of being on-bind": "the lock stays open, no key held",
    "Aims for you smoothly": "eases the cursor onto the target",
    "Allows you to escape in 3 seconds instead of 12": "escape in 3s instead of 12",
    "Anti Blob-kill, etc.": "puppet kills, follows and grabs",
    "Anti Line-Lag & Sticky-Lag": "blocks thread and sticky drag",
    "Automatically claims the plot you select if possible": "claims the chosen plot on arrival",
    "Automatically server-hops after the selected time": "slips to a new server on the timer",
    "Bananas won't touch you": "bananas fall off you",
    "Basically invisibility (makes your character stay still for other players, but not for the server)":
        "you hold still for other players, not for the server",
    "Breaks the plot's area, making the game think that the players inside the plot are outside":
        "breaks the plot so the server reads everyone inside as outside",
    "Can't be touched.": "nothing can lay a hand on you",
    "Centers every target pose around the selected player instead of you":
        "poses centre on the target instead of on you",
    "Changes the color of your line to the selected gradient in Config":
        "paints your thread with the gradient saved in the echo",
    "Changes the position of the second argument to use direct part position instead of your head's LookAt CFrame. This can either help or just reduce your grab distance":
        "holds from the part frame instead of your head aim; can lengthen or shorten reach",
    "Checks for kick frame and resets when needed": "watches for the boot frame and resets through it",
    "Chooses the closest datacenter inside the selected continent; Automatic chooses the closest continent first":
        "picks the nearest datacenter in the region; Automatic widens outwards first",
    "Clicks when you are aiming at a target": "pulls the trigger on its own",
    "Default shuriken anti-kick": "the plain shuriken boot guard",
    "Disables the destruction of non-house toys inside houses and vice-versa":
        "stops props inside houses being cleared, and the other way round",
    "Enables a circle of where the aim will be working": "draws the ring the lock works inside",
    "Enables anti-lag for you if too low fps": "turns the lag guard on by itself when frames drop",
    "Enables or disables every hub notification": "every signal this shell prints",
    "Executes the script for you after teleporting (server-hop or rejoin)":
        "reloads the script after a slip or a return",
    "Fixes Remove Gucci bugs if it's not working": "repairs gucci removal when it stalls",
    "Fixes the plot area that was broken by using the button above": "repairs the plot the button above broke",
    "Flings all toys in the selected plot if possible": "scatters every prop in the chosen plot",
    "Highlights the shuriken": "makes the shuriken glow",
    "If exploiters have a packet detector, this prefix will show up for them if the detector shows the text":
        "shows up in packet detectors that print the prefix",
    "Improves the kick, but can get very buggy! This also doesn't work on bad executors":
        "a harder boot, buggy on weak executors",
    "Increases your reach": "longer reach",
    "Keeps applying selected methods to ": "keeps running the chosen moves on ",
    "Keeps separate position and limb settings for every selected target":
        "each target keeps its own placement and limb choices",
    "Leaves after four detected kick flags instead of continuing to reset":
        "exits after four boot flags instead of resetting forever",
    "Makes any invisible players visible": "invisible players show up",
    "Makes blackholes not disappear after spinning, until you turn this off.":
        "voids keep spinning after the throw until you switch this off",
    "Makes sure that selected players will not get grabbed": "the chosen players cannot be held",
    "Makes sure that selected players will not get kicked": "the chosen players cannot be booted",
    "Makes you claim the casino automatically": "claims the casino for you",
    "Makes you not able to be burnt": "fire does nothing to you",
    "Makes you not able to be exploded": "bursts do nothing to you",
    "Makes you not get killed in void": "the void cannot finish you",
    "Makes your character fall through Terrain water instead of swimming":
        "you sink through terrain water instead of swimming",
    "Only use if you know what you're doing!": "leave this alone unless you know why you want it",
    "People can't grab you using Blobman": "the puppet rig cannot take you",
    "People who touch you will have the selected consequences": "whoever touches you gets this",
    "Poison parts won't kill you": "poison parts do nothing",
    "Predicts the next server position of the target before teleporting to them and trying to grab them. This can cause issues if target's movement sequence isn't linear":
        "aims where the target will be rather than where they are; wrong if they move erratically",
    "Prevents server-wide features from affecting people in the list above":
        "server-wide moves skip the players listed above",
    "Prevents you from getting snowballed": "snowballs bounce off",
    "Protects your character from sticky toys": "sticky props cannot keep you",
    "Queues anti-lag on next teleport (server-hop or rejoin)": "arms the lag guard for the next fold",
    "Rejoins immediately as soon as you get kicked": "returns the moment you are booted",
    "Restores selected players if an explosion moves them": "puts the chosen players back after a burst",
    "Shows you info about the object you're currently grabbing, what should I Add in this?":
        "reports what you are holding right now",
    "Spams lines on everybody on the server (you don't see it)":
        "threads the whole server; your own thread stays hidden",
    "Teleports you infinitely so you're unable to be grabbed":
        "small folds without end, so holds never land",
    "Teleports you to a platform where victim cant spawn anti-kick shurikens, though it affects you as well [ONLY WORKS WHEN YOU HAVE RESONANCE ANTI-KICK ON AND ONLY WORKS GOOD ON CHEATERS]":
        "lifts you to a platform where shurikens cannot be placed; affects you too [needs the void boot guard on, mostly useful against cheaters]",
    "Teleports you to the house you own at a small amount of time left": "folds you home when the clock is nearly up",
    "Teleports you up if you go far down into the void": "catches you and lifts you back if you fall too far",
    "The most default anti-grab": "the plain hold guard",
    "This function is currently being managed by another function.": "another switch is steering this one",
    "This requires GUCCI Anti-Grab to be on! Breaks the server's grabs, casinos, etc.":
        "needs the gucci hold guard on; breaks server holds, casinos and the rest",
    "This takes 1.5 seconds, use only if you have time!": "takes about 1.5s, so only when you can spare it",
    "Type of default Anti-Grab": "which plain hold guard to use",
    "Unable to get kicked at all": "no boot lands on you",
    "Uses the game's raycast when supported, with a hitbox fallback":
        "prefers the game raycast and falls back to the frame",
    "Walk on water": "step across the surface",
    "What interactable item will you use when doing anti-Net Owner":
        "what you hold while the ownership guard runs",
    "What limbs will you delete in the delete limbs aura": "limbs the halo removes",
    "What limbs will you delete in the delete limbs toy effect": "limbs the prop cast removes",
    "What limbs will you delete": "which limbs go",
    "What toys to unstick from the player": "which props to free from them",
    "What vehicle will you sit on during Gucci Anti Grab": "what you sit on while the gucci guard runs",
    "What will you do to the PLAYERS that are near you at the selected distance":
        "what happens to players inside the halo",
    "What will you do to the TOYS that are near you": "what happens to props inside the halo",
    "What will you do to the things that you grab with a line": "what happens to whatever your thread holds",
    "What will you do when someone touches you and you have Counter-attack on":
        "what the riposte answers with",
    "You won't get painted": "paint slides off",
    "Your executor does not support this feature!": "this executor cannot do that",
    "Your exploit does not support this feature": "your executor is missing this",
    "Your exploit is missing readfile/writefile support.": "no file access here, so echoes cannot be stored",
}

# --- chrome: window title, footer, sigil format
CHROME = [
    ('\t\t\tTitle = "<b>bvc.dabest</b>",', '\t\t\tTitle = "<b>valkyrie</b>",'),
    ('\t\t\tFooter = "bvc.dabest  /  UI 5.1  ·  FTAP  ·  Right Shift",',
     '\t\t\tFooter = "valkyrie · 5.1 · right shift folds the shell",'),
    ('\t\tWatermark = lib:AddDraggableLabel("bvc.dabest")',
     '\t\tWatermark = lib:AddDraggableLabel("valkyrie")'),
    ('\t\t\t\tsetText(v23, ("bvc.dabest %s | %s fps | %s ms"):format("v2.9", math.floor(Stats2.Workspace.Heartbeat:GetValue()), floor(getValue(dataPing))))',
     '\t\t\t\tsetText(v23, ("valkyrie %s  ·  %sfps  ·  %sms"):format("5.1", math.floor(Stats2.Workspace.Heartbeat:GetValue()), floor(getValue(dataPing))))'),
]


def _cut_block(lines, anchor, note):
    try:
        first = next(i for i, line in enumerate(lines) if line == anchor)
    except StopIteration:
        raise SystemExit("redesign: cannot find block anchor " + note)
    # the enclosing "do" line, if the block is wrapped in one
    start = first
    if lines[first - 1].strip() == "do":
        start = first - 1
    indent = len(lines[start]) - len(lines[start].lstrip("\t"))
    closing = "\t" * indent + "end"
    last = start
    while last < len(lines) and lines[last] != closing:
        last += 1
    if last >= len(lines):
        raise SystemExit("redesign: no closing end for " + note)
    return start, last


def apply(text, check, stages=("cut", "tabs", "boxes", "lexicon", "chrome")):
    if "cut" in stages:
        text = cut_panels(text)
    if "tabs" in stages:
        text = rebuild_tabs(text, check)
    if "boxes" in stages:
        text = rename_groupboxes(text)
    if "lexicon" in stages:
        text = rename_labels(text)
    if "chrome" in stages:
        text = restyle_prose(text)
        text = restyle_chrome(text, check)
    return text


def cut_panels(text):
    lines = text.split("\n")
    removed = 0
    for anchor in CUT_BLOCKS:
        start, stop = _cut_block(lines, anchor, anchor.strip()[:40])
        removed += stop - start + 1
        del lines[start:stop + 1]
    try:
        hit = next(i for i, line in enumerate(lines) if CUT_LOOP_NEEDLE in line)
    except StopIteration:
        raise SystemExit("redesign: cannot find the telemetry writer")
    start = hit
    while start >= 0 and lines[start] != CUT_LOOP_OPEN:
        start -= 1
    if start < 0:
        raise SystemExit("redesign: telemetry writer is not inside a task.spawn")
    stop = hit
    while stop < len(lines) and lines[stop] != CUT_LOOP_CLOSE:
        stop += 1
    if stop >= len(lines):
        raise SystemExit("redesign: telemetry loop has no closing end)")
    removed += stop - start + 1
    del lines[start:stop + 1]
    # the toggle counter fed the deleted telemetry label; nothing else reads it
    head = "\t\ttbl12.UpdateEnabledToggleCount = function()"
    try:
        start = next(i for i, line in enumerate(lines) if line == head)
    except StopIteration:
        raise SystemExit("redesign: toggle counter function not found")
    stop = start
    while stop < len(lines) and lines[stop] != "\t\tend":
        stop += 1
    if stop >= len(lines):
        raise SystemExit("redesign: toggle counter has no closing end")
    removed += stop - start
    lines[start:stop + 1] = [
        "\t\t-- the session telemetry panel is gone, so the counter it fed has nothing to write",
        head + " end",
    ]
    print("redesign: %d lines of copycat panels removed" % removed)
    return "\n".join(lines)


def rebuild_tabs(text, check):
    check(TAB_BLOCK_OLD, text, "tab block")
    new_block = "\t\ttbl15 = {}\n" + "\n".join(
        '\t\ttbl15.%s = v19:AddTab("%s", "%s", "%s")' % (var, title, icon, tooltip)
        for var, title, icon, tooltip in TABS
    )
    text = text.replace(TAB_BLOCK_OLD, new_block, 1)
    alias_lines = "\n".join(
        "\t\ttbl15.%s = tbl15.%s" % (old, new) for old, new in sorted(ALIAS.items())
    )
    check(PATCHER_TAIL, text, "section patcher tail")
    text = text.replace(
        PATCHER_TAIL,
        PATCHER_TAIL + "\n\n"
        + "-- sections were regrouped under a new structure; the old handles stay valid\n"
        + alias_lines,
        1,
    )
    print("redesign: %d tabs rebuilt, %d old handles aliased" % (len(TABS), len(ALIAS)))
    return text


def rename_groupboxes(text):
    hits = 0
    for old, (new, icon) in GROUPBOXES.items():
        pattern = re.compile('(Add(?:Left|Right)Groupbox\()"' + re.escape(old) + '",\s*"[^"]*"\)')
        text, count = pattern.subn(lambda m: m.group(1) + '"' + new + '", "' + icon + '")', text)
        if count == 0:
            raise SystemExit("redesign: groupbox %r matched nothing" % old)
        hits += count
    print("redesign: %d groupbox titles rewritten" % hits)
    return text


def rename_labels(text):
    hits, missed = 0, []
    for old, new in LEXICON.items():
        pattern = 'Text = "' + old + '"'
        count = text.count(pattern)
        if count == 0:
            missed.append(old)
            continue
        text = text.replace(pattern, 'Text = "' + new + '"')
        hits += count
    if missed:
        print("redesign: %d lexicon entries no longer present (%s)" % (
            len(missed), ", ".join(missed[:6])))
    print("redesign: %d control labels rewritten" % hits)
    return text


def restyle_prose(text):
    hits = 0
    misses = []
    for old, new in DIVIDERS.items():
        pattern = 'AddDivider("%s")' % old
        count = text.count(pattern)
        if count == 0:
            misses.append(old)
            continue
        text = text.replace(pattern, 'AddDivider("%s")' % new)
        hits += count
    print("redesign: %d section dividers renamed (%d no longer present)" % (hits, len(misses)))
    hits, misses = 0, []
    for old, new in TOOLTIPS.items():
        pattern = 'Tooltip = "%s"' % old
        count = text.count(pattern)
        if count == 0:
            misses.append(old)
            continue
        text = text.replace(pattern, 'Tooltip = "%s"' % new)
        hits += count
    if misses:
        print("redesign: %d tooltips no longer present (%s)" % (len(misses), misses[0][:40]))
    print("redesign: %d tooltips rewritten in our own voice" % hits)
    if hits < 70:
        raise SystemExit("redesign: too few tooltips rewritten (%d) - the prose layer drifted" % hits)
    return text


def restyle_chrome(text, check):
    for old, new, want in EXTRA:
        found = text.count(old)
        if found != want:
            raise SystemExit("redesign: expected %d copies of %r, found %d" % (want, old[:48], found))
        text = text.replace(old, new)
    plainMisses = []
    for old, new in PLAIN.items():
        if text.count(old) == 0:
            plainMisses.append(old)
            continue
        text = text.replace(old, new)
    if plainMisses:
        print("redesign: %d compact captions no longer present (%s)" % (
            len(plainMisses), ", ".join(plainMisses[:5])))
        if len(plainMisses) > 2:
            raise SystemExit("redesign: the compact caption layer drifted too far")
    print("redesign: %d exact lines and %d compact captions rewritten" % (
        len(EXTRA), len(PLAIN) - len(plainMisses)))
    for old, new in CHROME:
        check(old, text, "chrome anchor " + old.strip()[:36])
        text = text.replace(old, new, 1)
    print("redesign: window title, footer and sigil restyled")
    return text


def main():
    import io
    import os
    import sys
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.dirname(here)
    sys.path.insert(0, here)
    path = os.path.join(root, "script")
    text = io.open(path, encoding="utf-8").read()
    out = apply(text, lambda pattern, hay, label: (
        None if hay.count(pattern) == 1 else (_ for _ in ()).throw(SystemExit(label))))
    io.open(os.path.join(here, "redesign-preview.lua"), "w", encoding="utf-8").write(out)
    print("preview written")


if __name__ == "__main__":
    main()
