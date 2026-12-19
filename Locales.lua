-- ScheduleWoW: Localization (English default, French when client locale is frFR, /sw lang to override)
local _, ns = ...

local L = {}
ns.L = L

-- General
L.TITLE = "ScheduleWoW"
L.TAB = "Planner"
L.TAB_DISPOS = "Availability"
L.TAB_EVENTS = "Events"
L.TODAY = "Today"
L.SAVE = "Save"
L.CANCEL = "Cancel"
L.EDIT = "Edit"
L.DELETE = "Delete"
L.CLOSE = "Close"
L.INVITE = "Invite"
L.WHISPER = "Msg"
L.ALL = "All"
L.ANY_INSTANCE = "Any / All"
L.ANY_RAID = "Any raid (decide later)"
L.ANY_DUNGEON = "Any dungeon (decide later)"
L.OTHER = "Other"
L.OTHER_HINT = "Custom (max 40 chars)"
L.OTHER_LABEL = "Note (optional, max 40 chars):"
L.YES_BTN = "Yes"
L.NO_BTN = "No"
L.UPCOMING = "Upcoming"
L.FOREVER_TAG = "Forever"
L.FLEX_TAG = "Flex"
L.LEVEL_FMT = "[%d]"
L.PLAYERS_SHORT = "%dp"
L.AVAILABLE = "available"
L.SYNCING = "Syncing with the guild..."
L.LOADED = "v%s loaded. Type /sw to open the planner."
L.MONTH_FIRST = true -- "Dec 15" / "12/15" (frFR: "15 déc." / "15/12")
L.UNDO = "Undo"
L.CONFIRM_UNAVAILABLE = "Could not show the confirmation dialog; nothing was changed."
L.SETTINGS = "Settings"
L.ANIMATIONS = "Animations"
L.SYNC_ACTIVE = "Syncing..."
L.SLOT_SAVED = "Availability saved."
L.SLOT_DELETED = "Availability deleted."
L.SLOT_TOO_LONG = "An availability can't last more than 48 hours."
L.SLOT_CHANGED = "This availability changed or was deleted meanwhile. Reopen it and try again."
L.EVENT_SAVED = "Event saved."
L.EVENT_DELETED = "Event deleted."
L.CHECKIN_SAVED = "Sign-up: %s"
L.CONFIRM_DELETE_EVENT = "Delete \"%s\"?\nEveryone's sign-ups for this event will be lost."
L.EMPTY_WEEK_HINT = "Drag on the grid to share when you're available"
L.SIDE_SUMMARY = "%d player(s)"
L.TIME_FILTER_TIP = "Click to clear the time filter"
L.HEAT_HINT = "Click: list these players  -  Drag: add a slot"
L.HEAT_HEADER_FMT = "%s - %s: %d %s"
L.HEAT_MORE = "+%d more - click to list all"
L.FULL_GROUP = "Full group possible (tank, healer, 3 DPS)"
L.FULL_GROUP_5 = "Full 5p group possible (1T, 1H, 3D)"
L.FULL_GROUP_10 = "Full 10p raid possible (2T, 2H, 6D)"
L.FULL_GROUP_20 = "Full 20p raid possible (2T, 4H, 14D)"
L.EVENTS_COUNT = "%d event(s)"
L.SLOT_SAVE_FAILED = "Could not save this availability."
L.EVENT_SAVE_FAILED = "Could not save this event."
L.ROSTER_LOADING = "Waiting for the guild roster to load. Try again in a moment."
L.QUOTA_REACHED = "Storage limit reached for your character."

-- Roles
L.ROLES = "Roles:"
L.ROLE_TANK = "Tank"
L.ROLE_HEAL = "Heal"
L.ROLE_DPS = "DPS"
L.ROLE_TANK_SHORT = "T"
L.ROLE_HEAL_SHORT = "H"
L.ROLE_DPS_SHORT = "D"
L.NO_ROLE = "Check at least one role."

-- Activities
L.ACTIVITIES = "Activities:"
L.AVAILABLE_FOR = "Available for:"
L.EXP = "Leveling"
L.DUNGEONS = "Dungeons"
L.RAIDS = "Raids"
L.EXP_SHORT = "XP"
L.DUNGEONS_SHORT = "Dung."
L.RAIDS_SHORT = "Raid"
L.NO_CATEGORY = "Check at least one activity."

-- Dispos tab
L.YOUR_SLOT = "Your availability"
L.NEW_SLOT = "New availability"
L.NEW_AVAILABILITY = "+ Add Slot"
L.DUPLICATE_TOMORROW = "Duplicate to tomorrow"
L.GUILD_LIST = "Guild availability"
L.FILTER_ROLE = "Role:"
L.FILTER_CAT = "Type:"
L.FILTER_LEVEL = "Lvl:"
L.LEVEL_ALL = "All"
L.LEVEL_NEAR = "My lvl"
L.LEVEL_60 = "60"
L.GROUP_TARGET = "Goal:"
L.SEARCH_HINT = "Filter instances..."
L.MY_LEVEL_ONLY = "My level"
L.EVENT_MARKER_TIP = "Scheduled event"
L.NOBODY = "Nobody has shared a slot for this day yet."
L.NOBODY_FILTER = "No guild members match the active filters."
L.NOT_IN_GUILD = "You need to be in a guild to share availability and events."
L.HELP_DISPOS = "Drag to add a slot or click '+ Add Slot'. Drag a slot to move or resize it. Right-click for menu."
L.TOOLTIP_CLICK = "Click: open the planner"
L.TOOLTIP_RIGHT_CLICK = "Right-click: quick menu"
L.TOOLTIP_DRAG = "Drag: move this button"
L.TOOLTIP_PLANNER_BTN = "Open ScheduleWoW guild planner"
L.TOOLTIP_SLOT = "Click: edit  -  Drag: move  -  Edges: resize  -  Right-click: menu"
L.TOO_FAR = "You can't schedule more than 30 days ahead."
L.PAST = "This time has already passed."

-- Events tab
L.NEW_EVENT = "+ New Event"
L.CREATE_EVENT = "Create Event"
L.EDIT_EVENT = "Edit Event"
L.EVENT_TYPE_RAID = "Raid"
L.EVENT_TYPE_DUNGEON = "Dungeon"
L.EVENT_TYPE_CUSTOM = "Custom"
L.EVENT_INSTANCE = "Instance or Title:"
L.EVENT_TITLE_HINT = "Event title (max 40 chars)"
L.EVENT_DATE = "Date:"
L.EVENT_START = "Start:"
L.EVENT_END = "End:"
L.EVENT_NOTE = "Note (optional, max 100 chars):"
L.EVENT_ORGANIZER = "Organizer: %s"
L.EVENT_NO_TITLE = "Select an instance or enter a title."
L.EVENT_MULTI_HINT = "Several choices allowed (max %d)"
L.EVENT_MAX_INSTANCES = "Up to %d instances per event."
L.EVENT_BAD_TIME = "End time must be after start time."
L.EVENT_NOT_AUTHOR = "Only the event creator can edit or delete it."
L.EVENT_SELECT_HINT = "Right-click an event to sign up quickly."
L.EVENTS_WEEK_LIST = "This week"
L.NO_EVENTS = "No guild events scheduled for this week."
L.HELP_EVENTS = "Drag on the grid (even over an event) or click '+ New Event'. Click an event to sign up."
L.TOOLTIP_EVENT = "Click: sign up & roster  -  Right-click: quick sign-up"
L.DAY_FILTER_TIP = "Click to show all events this week"
L.ANNOUNCE_GUILD = "Announce /g"
L.ANNOUNCE_HINT = "/sw to sign up"
L.ANNOUNCE_SENT = "Event announced in guild chat."
L.ANNOUNCE_COOLDOWN = "Please wait a few seconds before announcing again."
L.COPY_DISCORD = "Discord"
L.DISCORD_TITLE = "Copy for Discord"
L.DISCORD_HINT = "Press Ctrl+C to copy, then paste into Discord (timestamps adapt to each player's timezone)."

-- Check-in & Roster
L.MY_CHECKIN = "My sign-up"
L.MY_CHECKIN_FMT = "My sign-up: %s"
L.IN_GROUP_TAG = "In group"
L.ONLINE_TAG = "Online"
L.OFFLINE_TAG = "Offline"
L.STATUS_YES = "Signed up"
L.STATUS_MAYBE = "Maybe"
L.STATUS_NO = "Absent"
L.STATUS_NONE = "No response"
L.ROSTER_COUNTS = "Signed up: %d  |  Maybe: %d  |  Absent: %d"
L.ROSTER_FLEX_FMT = "%s (%d, +%d flex)"
L.ROSTER_GROUP_FMT = "%s (%d)"
L.INVITE_ALL = "Invite all signed up"
L.INVITE_NONE = "No signed-up players to invite (already grouped or nobody signed up)."
L.INVITE_ALL_OFFLINE = "All signed-up players are currently offline or already grouped."
L.INVITE_STARTED = "Inviting %d signed-up player(s)..."
L.INVITE_STARTED_OFFLINE = "Inviting %d online player(s) (%d offline skipped)..."
L.INVITE_DUNGEON_CAP = "5-player dungeon: inviting %d player(s) to fill the party (not converting to raid)."
L.INVITE_DUNGEON_FULL = "Your 5-player party is already full."
L.INVITE_NOT_LEADER = "You must be the party leader to convert the group to a raid."
L.INVITE_WAIT_RAID = "Waiting for the first player to join before converting to raid..."
L.INVITE_CONVERTING = "Converting party to raid..."
L.INVITE_DONE = "Finished inviting signed-up players."
L.INVITE_TIMEOUT = "Timed out waiting for a player to join for raid conversion."
L.INVITE_CONVERT_FAILED = "Could not convert the party to a raid. Invitations stopped."
L.RELAYED_OWN_RECORDS = "%d entries in your name were received via %s. Edited from another PC or after a reinstall? If not, check them and fix them."
L.RELAY_SETTING_LABEL = "Accept relayed data from"
L.RELAY_LABEL_FMT = "Accept relayed data from: %s"
L.RELAY_SETTING_HELP = "Guildmates can pass on data from players who are offline. Data sent directly by its author is always accepted. Restrict relays to trusted ranks if someone tampers with the calendar."
L.RELAY_MODE_GUILD = "the whole guild"
L.RELAY_MODE_RANK = "rank %s and above"
L.RELAY_MODE_NONE = "nobody (direct data only)"
L.RELAY_CURRENT = "Relays accepted from: %s"
L.RELAY_USAGE = "Usage: /sw relay guild | rank <N> | none"
L.DEMO_ON = "Demo mode ON: sample guildmates and events. Nothing is saved or sent to your guild. Type /sw demo again (or /reload) to exit."
L.DEMO_OFF = "Demo mode OFF: back to your guild's real data."
L.DEMO_BLOCKED = "Demo mode: invites, whispers and guild chat are disabled."
L.DEMO_BADGE = "DEMO"
L.DEMO_EXIT_SHORT = "Exit"
L.DEMO_BADGE_TIP = "Demo mode active: fake guild data, nothing is saved or sent. Click Exit to return to your guild."
L.RELAY_RANK_LINE = "  %d. %s"
L.RELAY_INVALID_RANK = "Invalid rank. Guild ranks:"
L.SHOW_MINIMAP = "Minimap button"
L.MINIMAP_SHOWN = "Minimap button shown."
L.MINIMAP_HIDDEN = "Minimap button hidden. Type /sw minimap to show it again."
L.SYNC_NOW = "Sync now"
L.LANG_SETTING = "Language"
L.LANG_AUTO = "Auto (game)"
L.LANG_EN = "English"
L.LANG_FR = "Français"
L.UI_SCALE = "Window scale"
L.BINDING_TOGGLE = "Toggle ScheduleWoW"

-- Calendar labels
L.DAYS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
L.MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- Language override
L.LANG_SET = "Addon language: %s. Type /reload to apply it everywhere."
L.LANG_USAGE = "Usage: /sw lang en | fr | auto (auto = game language)"

-- Quick guide (? button, first launch, /sw help)
L.HELP_TITLE = "Quick guide"
L.HELP_BUTTON_TIP = "Quick guide: how the planner works"
L.HELP_STEPS = {
    { "1. Share when you can play", "In the Availability tab, drag on the grid to add a slot with your roles and what you want to do. Drag a slot to move it, its edges to resize it." },
    { "2. See when the guild is online", "Shaded columns show guildmates' availability; a teal outline means a full group (5p, 10p or 20p) is possible. Click a shaded area to list those players." },
    { "3. Create an event", "In the Events tab, click '+ New Event' or drag on the grid. Pick one or several dungeons or raids, or a custom title. Several events can share the same hours." },
    { "4. Sign up", "Click an event, check your roles, then answer Signed up, Maybe or Absent. Right-click an event to answer quickly." },
    { "5. Form the group", "The organizer clicks 'Invite all signed up': everyone signed up is invited, and the party becomes a raid when needed." },
}
L.HELP_NOTE = "Everything syncs through the guild: your guildmates need the addon too. Reopen this guide with the ? button or /sw help."
L.HELP_DEMO = "Try the demo"
L.HELP_DEMO_EXIT = "Exit the demo"

-- English snapshot, so the language can be switched back at runtime.
local EN = {}
for k, v in pairs(L) do
    EN[k] = v
end

local function ApplyFrench()
    -- General
    L.TAB = "Planning"
    L.TAB_DISPOS = "Dispos"
    L.TAB_EVENTS = "Événements"
    L.TODAY = "Aujourd'hui"
    L.SAVE = "Valider"
    L.CANCEL = "Annuler"
    L.EDIT = "Modifier"
    L.DELETE = "Supprimer"
    L.CLOSE = "Fermer"
    L.INVITE = "Inviter"
    L.WHISPER = "MP"
    L.ALL = "Tous"
    L.ANY_INSTANCE = "Au choix / Tous"
    L.ANY_RAID = "N'importe quel raid (à définir)"
    L.ANY_DUNGEON = "N'importe quel donjon (à définir)"
    L.OTHER = "Autre"
    L.OTHER_HINT = "Texte libre (40 car. max)"
    L.OTHER_LABEL = "Note (optionnelle, 40 car. max) :"
    L.YES_BTN = "Oui"
    L.NO_BTN = "Non"
    L.UPCOMING = "À venir"
    L.FOREVER_TAG = "Forever"
    L.FLEX_TAG = "Flex"
    L.PLAYERS_SHORT = "%dj"
    L.AVAILABLE = "dispo"
    L.SYNCING = "Synchronisation avec la guilde..."
    L.LOADED = "v%s chargé. Tape /sw pour ouvrir le planning."
    L.MONTH_FIRST = false
    L.UNDO = "Annuler"
    L.CONFIRM_UNAVAILABLE = "Impossible d'afficher la confirmation ; rien n'a été modifié."
    L.SETTINGS = "Réglages"
    L.ANIMATIONS = "Animations"
    L.SYNC_ACTIVE = "Synchro..."
    L.SLOT_SAVED = "Dispo enregistrée."
    L.SLOT_DELETED = "Dispo supprimée."
    L.SLOT_TOO_LONG = "Une dispo ne peut pas durer plus de 48 h."
    L.SLOT_CHANGED = "Cette dispo a changé ou a été supprimée entre-temps. Rouvre-la et réessaie."
    L.EVENT_SAVED = "Événement enregistré."
    L.EVENT_DELETED = "Événement supprimé."
    L.CHECKIN_SAVED = "Inscription : %s"
    L.CONFIRM_DELETE_EVENT = "Supprimer « %s » ?\nLes inscriptions de tous les membres seront perdues."
    L.EMPTY_WEEK_HINT = "Glisse dans la grille pour indiquer quand tu es dispo"
    L.SIDE_SUMMARY = "%d joueur(s)"
    L.TIME_FILTER_TIP = "Clic : retirer le filtre horaire"
    L.HEAT_HINT = "Clic : lister ces joueurs  -  Glisser : poser un créneau"
    L.HEAT_HEADER_FMT = "%s - %s : %d %s"
    L.HEAT_MORE = "+%d de plus - clic pour tout voir"
    L.FULL_GROUP = "Groupe complet possible (tank, heal, 3 DPS)"
    L.FULL_GROUP_5 = "Groupe 5j complet possible (1T, 1H, 3D)"
    L.FULL_GROUP_10 = "Raid 10j complet possible (2T, 2H, 6D)"
    L.FULL_GROUP_20 = "Raid 20j complet possible (2T, 4H, 14D)"
    L.EVENTS_COUNT = "%d événement(s)"
    L.SLOT_SAVE_FAILED = "Impossible d'enregistrer cette disponibilité."
    L.EVENT_SAVE_FAILED = "Impossible d'enregistrer cet événement."
    L.ROSTER_LOADING = "Chargement du roster de guilde en cours. Réessaie dans un instant."
    L.QUOTA_REACHED = "Limite de stockage atteinte pour ton personnage."

    -- Roles
    L.ROLES = "Rôles :"
    L.ROLE_TANK = "Tank"
    L.ROLE_HEAL = "Heal"
    L.ROLE_DPS = "DPS"
    L.ROLE_TANK_SHORT = "T"
    L.ROLE_HEAL_SHORT = "H"
    L.ROLE_DPS_SHORT = "D"
    L.NO_ROLE = "Coche au moins un rôle."

    -- Activities
    L.ACTIVITIES = "Activités :"
    L.AVAILABLE_FOR = "Disponible pour :"
    L.EXP = "EXP"
    L.DUNGEONS = "Donjons"
    L.RAIDS = "Raids"
    L.EXP_SHORT = "EXP"
    L.DUNGEONS_SHORT = "Donj."
    L.RAIDS_SHORT = "Raid"
    L.NO_CATEGORY = "Coche au moins une activité."

    -- Dispos tab
    L.YOUR_SLOT = "Ta disponibilité"
    L.NEW_SLOT = "Nouvelle disponibilité"
    L.NEW_AVAILABILITY = "+ Ajouter dispo"
    L.DUPLICATE_TOMORROW = "Dupliquer à demain"
    L.GUILD_LIST = "Dispos de la guilde"
    L.FILTER_ROLE = "Rôle :"
    L.FILTER_CAT = "Type :"
    L.FILTER_LEVEL = "Niv. :"
    L.LEVEL_ALL = "Tous"
    L.LEVEL_NEAR = "Mon niv."
    L.LEVEL_60 = "60"
    L.GROUP_TARGET = "Cible :"
    L.SEARCH_HINT = "Filtrer les instances..."
    L.MY_LEVEL_ONLY = "Mon niveau"
    L.EVENT_MARKER_TIP = "Événement prévu"
    L.NOBODY = "Personne n'a encore posé de créneau ce jour-là."
    L.NOBODY_FILTER = "Aucun membre ne correspond aux filtres actifs."
    L.NOT_IN_GUILD = "Tu dois être dans une guilde pour partager tes disponibilités et événements."
    L.HELP_DISPOS = "Glisse pour créer un créneau ou clique sur « + Ajouter dispo ». Glisse un créneau pour le déplacer/ajuster. Clic droit : menu."
    L.TOOLTIP_CLICK = "Clic : ouvrir le planning"
    L.TOOLTIP_RIGHT_CLICK = "Clic droit : menu rapide"
    L.TOOLTIP_DRAG = "Glisser : déplacer ce bouton"
    L.TOOLTIP_PLANNER_BTN = "Ouvrir le planning de guilde ScheduleWoW"
    L.TOOLTIP_SLOT = "Clic : modifier  -  Glisser : déplacer  -  Bords : ajuster  -  Clic droit : menu"
    L.TOO_FAR = "Tu ne peux pas planifier à plus de 30 jours."
    L.PAST = "Ce moment est déjà passé."

    -- Events tab
    L.NEW_EVENT = "+ Nouvel événement"
    L.CREATE_EVENT = "Nouvel événement"
    L.EDIT_EVENT = "Modifier l'événement"
    L.EVENT_TYPE_RAID = "Raid"
    L.EVENT_TYPE_DUNGEON = "Donjon"
    L.EVENT_TYPE_CUSTOM = "Autre"
    L.EVENT_INSTANCE = "Instance ou titre :"
    L.EVENT_TITLE_HINT = "Titre libre (40 car. max)"
    L.EVENT_DATE = "Date :"
    L.EVENT_START = "Début :"
    L.EVENT_END = "Fin :"
    L.EVENT_NOTE = "Note (optionnelle, 100 car. max) :"
    L.EVENT_ORGANIZER = "Organisé par %s"
    L.EVENT_NO_TITLE = "Choisis une instance ou saisis un titre."
    L.EVENT_MULTI_HINT = "Plusieurs choix possibles (max %d)"
    L.EVENT_MAX_INSTANCES = "%d instances maximum par événement."
    L.EVENT_BAD_TIME = "L'heure de fin doit être après l'heure de début."
    L.EVENT_NOT_AUTHOR = "Seul le créateur de l'événement peut le modifier ou le supprimer."
    L.EVENT_SELECT_HINT = "Clic droit sur un événement : inscription rapide."
    L.EVENTS_WEEK_LIST = "Cette semaine"
    L.NO_EVENTS = "Aucun événement de guilde prévu cette semaine."
    L.HELP_EVENTS = "Glisse dans la grille (même sur un événement) ou clique sur « + Nouvel événement ». Clique sur un événement pour t'inscrire."
    L.TOOLTIP_EVENT = "Clic : s'inscrire et voir les inscrits  -  Clic droit : inscription rapide"
    L.DAY_FILTER_TIP = "Clic : afficher tous les événements de la semaine"
    L.ANNOUNCE_GUILD = "Annoncer /g"
    L.ANNOUNCE_HINT = "/sw pour s'inscrire"
    L.ANNOUNCE_SENT = "Événement annoncé en canal de guilde."
    L.ANNOUNCE_COOLDOWN = "Patiente quelques secondes avant de réannoncer."
    L.COPY_DISCORD = "Discord"
    L.DISCORD_TITLE = "Copier pour Discord"
    L.DISCORD_HINT = "Appuie sur Ctrl+C pour copier, puis colle sur Discord (les dates s'adaptent au fuseau de chacun)."

    -- Check-in & Roster
    L.MY_CHECKIN = "Mon inscription"
    L.MY_CHECKIN_FMT = "Mon inscription : %s"
    L.IN_GROUP_TAG = "Groupé"
    L.ONLINE_TAG = "En ligne"
    L.OFFLINE_TAG = "Hors ligne"
    L.STATUS_YES = "Inscrit"
    L.STATUS_MAYBE = "Peut-être"
    L.STATUS_NO = "Absent"
    L.STATUS_NONE = "Non répondu"
    L.ROSTER_COUNTS = "Inscrits : %d  |  Peut-être : %d  |  Absents : %d"
    L.ROSTER_FLEX_FMT = "%s (%d, +%d flex)"
    L.ROSTER_GROUP_FMT = "%s (%d)"
    L.INVITE_ALL = "Inviter tous les inscrits"
    L.INVITE_NONE = "Aucun inscrit à inviter (déjà dans le groupe ou personne d'inscrit)."
    L.INVITE_ALL_OFFLINE = "Tous les inscrits sont actuellement hors ligne ou déjà groupés."
    L.INVITE_STARTED = "Invitation de %d inscrit(s)..."
    L.INVITE_STARTED_OFFLINE = "Invitation de %d joueur(s) en ligne (%d hors ligne ignoré(s))..."
    L.INVITE_DUNGEON_CAP = "Donjon 5 joueurs : invitation de %d joueur(s) pour compléter le groupe (pas de passage en raid)."
    L.INVITE_DUNGEON_FULL = "Ton groupe de 5 joueurs est déjà complet."
    L.INVITE_NOT_LEADER = "Tu dois être chef de groupe pour convertir en raid."
    L.INVITE_WAIT_RAID = "En attente qu'un premier joueur rejoigne pour convertir en raid..."
    L.INVITE_CONVERTING = "Conversion du groupe en raid..."
    L.INVITE_DONE = "Invitations des inscrits terminées."
    L.INVITE_TIMEOUT = "Délai dépassé en attendant un joueur pour la conversion en raid."
    L.INVITE_CONVERT_FAILED = "Impossible de convertir le groupe en raid. Invitations arrêtées."
    L.RELAYED_OWN_RECORDS = "%d entrées à ton nom reçues via %s. Modifiées depuis un autre PC ou après une réinstallation ? Sinon, vérifie-les et corrige-les."
    L.RELAY_SETTING_LABEL = "Accepter les relais de"
    L.RELAY_LABEL_FMT = "Accepter les relais de : %s"
    L.RELAY_SETTING_HELP = "Les membres de la guilde peuvent transmettre les données des joueurs déconnectés. Les données envoyées directement par leur auteur sont toujours acceptées. Limite les relais aux rangs de confiance si quelqu'un trafique le planning."
    L.RELAY_MODE_GUILD = "toute la guilde"
    L.RELAY_MODE_RANK = "rang %s et au-dessus"
    L.RELAY_MODE_NONE = "personne (données directes uniquement)"
    L.RELAY_CURRENT = "Relais acceptés de : %s"
    L.RELAY_USAGE = "Usage : /sw relay guild | rank <N> | none"
    L.DEMO_ON = "Mode démo activé : membres et événements fictifs. Rien n'est sauvegardé ni envoyé à ta guilde. Retape /sw demo (ou /reload) pour quitter."
    L.DEMO_OFF = "Mode démo désactivé : retour aux vraies données de ta guilde."
    L.DEMO_BLOCKED = "Mode démo : invitations, MP et canal de guilde désactivés."
    L.DEMO_BADGE = "DÉMO"
    L.DEMO_EXIT_SHORT = "Quitter"
    L.DEMO_BADGE_TIP = "Mode démo actif : données fictives, rien n'est sauvegardé ni envoyé. Clique sur Quitter pour revenir à ta guilde."
    L.RELAY_RANK_LINE = "  %d. %s"
    L.RELAY_INVALID_RANK = "Rang invalide. Rangs de la guilde :"
    L.SHOW_MINIMAP = "Bouton minimap"
    L.MINIMAP_SHOWN = "Bouton minimap affiché."
    L.MINIMAP_HIDDEN = "Bouton minimap masqué. Tape /sw minimap pour le réafficher."
    L.SYNC_NOW = "Synchroniser maintenant"
    L.LANG_SETTING = "Langue"
    L.LANG_AUTO = "Auto (jeu)"
    L.LANG_EN = "English"
    L.LANG_FR = "Français"
    L.UI_SCALE = "Taille de la fenêtre"
    L.BINDING_TOGGLE = "Ouvrir / fermer ScheduleWoW"

    -- Calendar labels
    L.DAYS = { "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim" }
    L.MONTHS = { "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc." }

    -- Language override
    L.LANG_SET = "Langue de l'add-on : %s. Tape /reload pour l'appliquer partout."
    L.LANG_USAGE = "Usage : /sw lang en | fr | auto (auto = langue du jeu)"

    -- Quick guide
    L.HELP_TITLE = "Guide rapide"
    L.HELP_BUTTON_TIP = "Guide rapide : comment marche le planning"
    L.HELP_STEPS = {
        { "1. Indique quand tu peux jouer", "Dans l'onglet Dispos, glisse dans la grille pour poser un créneau avec tes rôles et ce que tu veux faire. Fais glisser un créneau pour le déplacer, ses bords pour l'ajuster." },
        { "2. Vois quand la guilde est là", "Les colonnes colorées montrent les dispos de la guilde ; un contour cyan signale qu'un groupe complet (5j, 10j ou 20j) est possible. Clique sur une zone colorée pour lister ces joueurs." },
        { "3. Crée un événement", "Dans l'onglet Événements, clique sur « + Nouvel événement » ou glisse dans la grille. Choisis un ou plusieurs donjons ou raids, ou un titre libre. Plusieurs événements peuvent avoir lieu en même temps." },
        { "4. Inscris-toi", "Clique sur un événement, coche tes rôles, puis réponds Inscrit, Peut-être ou Absent. Clic droit sur un événement pour répondre plus vite." },
        { "5. Forme le groupe", "L'organisateur clique sur « Inviter tous les inscrits » : tous les inscrits sont invités, et le groupe passe en raid si besoin." },
    }
    L.HELP_NOTE = "Tout se synchronise via la guilde : les membres de ta guilde doivent aussi avoir l'addon. Rouvre ce guide avec le bouton ? ou /sw help."
    L.HELP_DEMO = "Essayer la démo"
    L.HELP_DEMO_EXIT = "Quitter la démo"
end

local CLIENT_LOCALE = (GetLocale and GetLocale() == "frFR") and "frFR" or "enUS"

-- Active addon language: "enUS" or "frFR". Follows the client unless overridden (/sw lang).
ns.locale = CLIENT_LOCALE

-- Rebuilds L in place for the given language (nil or unknown = client language).
-- Frames already built keep their text until /reload.
function ns.SetLocale(code)
    local loc = (code == "enUS" or code == "frFR") and code or CLIENT_LOCALE
    for k in pairs(L) do
        L[k] = nil
    end
    for k, v in pairs(EN) do
        L[k] = v
    end
    if loc == "frFR" then ApplyFrench() end
    ns.locale = loc
    -- WoW Key Bindings display labels (used by Bindings.xml)
    if _G then
        _G.BINDING_HEADER_SCHEDULEWOW = L.TITLE
        _G.BINDING_NAME_SCHEDULEWOW_TOGGLE = L.BINDING_TOGGLE
    end
end

ns.SetLocale(nil)
