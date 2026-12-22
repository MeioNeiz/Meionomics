# Meionomics

## 1.7.0

- Buying stackable goods is stricter: if the auction house quotes any price but the one on the
  button, nothing is bought and the item is searched again (up to 10% more used to be paid).
  The Shopping button shows the exact price, copper included
- Buyout on a stackable item in Browse and Sniper now opens Blizzard's own window with the
  quantity and total first (it used to buy the whole row at once)
- When the auction house is slow or never answers, a purchase is no longer offered twice
  If an answer never comes, buying stackable goods here waits until you log out and in
  (Blizzard's Buy tab still works)
- The Sell key posts the row you selected, as the button says; double-clicking a row that
  can't be bought or posted no longer acts on the next one
- Sell tab: if the item in the box moves in your bags, another one is put in at your price;
  if a different item took its place, the box is emptied. After Create Auction, a line says
  when the post is waiting, refused or may have been dropped
- Blizzard's price warning on its Sell tab no longer disappears while Sell from bags waits for
  a confirm
- Changing the auction length or reading the prices again while the auction house asks to
  confirm a price drops the question, so an old price can't go up
- Sniper lists likely deals as it sweeps, in grey until their auctions are read, and searches
  pause while you are on another tab
- Pressing Shift over an item tooltip no longer redraws it in a fight, where that could raise an
  error; hover the item again for the full details
- The Profit list rebuilds less often while you craft a batch: it could freeze the game for a
  moment on every craft
- The shopping list keeps buying from auctions still up when the last scan had fewer
- New, off by default (/meio searches on): saved searches on the search box, with TSM's added
  once, and Buy several: one item across sellers, cheapest first, never over the price each
  you set
- New, off by default (/meio postcheck on): Sell from bags lists the items you usually post
  first, and a price far under usual needs a second press
- New, off by default (/meio sellgear on, or Settings): Sell junk also takes gear Leveling BiS
  has no use for

## 1.6.0

- Routes count the skill points from crafting a step's own mats (powder, bolts) and the time
  those crafts take, so the queue no longer makes mats for a step it then skips
- Auction lengths are Forever's 2, 8 and 24 hours (they showed as 12, 24 and 48), and posts
  you made before are read with the right length
- Deposits follow Forever's rule, 5, 20 or 60% of the vendor price by length, when an item
  has no posts of yours to go by
- Low price warning (off by default; Settings or /meio lowprice on): a red line under Post on
  the Sell tab when the price is far under the item's usual price, where one cheap listing
  sets Blizzard's default, or nets less than a vendor pays. Post still works
- Route arrows to trainers and vendors (off by default; Settings or /meio arrows on): a route step you
  haven't learnt names the nearest trainer or pattern vendor, and Alt+right-click points the
  arrow there (Meio Map, TomTom or the map pin); vendor-bought mats name their nearest vendor
  and a click points there. Needs QuestieDB
- Your own ledger: sales, buys, expired and cancelled auctions, mail gold and vendor trades
  are recorded per realm. With TSM, TSM's accounting stays what prices read (/meio ledger
  own on to read yours); without TSM, yours is read. /meio ledger shows the totals
- Meio Hub's launcher shows how many crafts are queued

## 1.5.1

- Counts on alts and in your bank now also come from Meio Bags when Syndicator isn't
  installed (Syndicator still comes first when it is); the Worth window says so
- Route options > Fewer steps: a route with fewer recipes to learn and stock for, and fewer
  trainer trips, for a little more gold (off by default)

## 1.5.0

- Lock this route (Skill-up > Route options): the steps stay put as prices change, so the
  route you bought mats for doesn't recalculate under you; costs follow today's prices, a
  step you can no longer use is planned again, and it unlocks itself at its target
- Without TSM: sold a day on this realm is guessed from your own AH scans (after a day or
  two of them) and shown as "~N/day here (guess)" in routes, flips, tooltips and Best way
  to sell; with no data at all it says "no sales data" instead of "won't sell"
- Without TSM: the first full AH scan replans routes at once, and before any scan the route
  says to open the auction house
- Queue enough to finish (Skill-up > Route options): the average as before, or enough crafts
  that the route finishes 85, 95 or 99% of the time, or your own figure
- Queue tab: Route to... queues the cheapest route from your skill to the one you type;
  Ctrl+Shift-click a craft to queue enough of it to reach a skill
- The queue no longer waits on a recipe you haven't learnt yet when the crafts after it get
  you there; a note says what to learn to finish
- Route "Other recipes" are listed cheapest first, and their hover says how much of the
  saving rests on the crafts selling

## 1.4.1

- The shopping list buys a missing tool (Blacksmith Hammer) instead of making it when you
  can't learn its recipe before the craft that needs it goes grey
- Routes: a mat you hold is kept to sell only when that beats crafting a replacement,
  counting the craft's time
- Mats you hold never count at more than a vendor sells them for, so the route no longer
  buys Weak Flux at the vendor while keeping yours to sell

## 1.4.0

- Invest (Flips tab): say how much gold you'd put in a day and see what to buy or craft for
  the most back, beside what TSM's ledger says you made with your gold
- Train queue recipes: a button under a trainer's window learns the recipes your queue
  still needs that this trainer teaches, in queue order, as far as your gold goes
- Bank, mailbox and guild bank mats each count or not for the queue and routes (Queue tab
  menu, Settings, `/meio craft bank|mail|guild`)
- The shopping list stops where the AH or your gold runs out, and says what is short
- The shopping list buys a queued recipe's pattern when it's on the AH (or for less than
  the trainer's fee); Craft next learns it from your bags when its turn comes
- The queue no longer buys or makes again what earlier queued crafts make, buys a missing
  tool when that is cheaper than making it, and crafts each step's materials just before it
- Routes: mats you hold make a step cheaper ("own -X"), and your alts' professions and your
  other one count too: mats another route needs say whose, so you can mail them
- Use my mats first: your mats count at what they'd sell for, and it stops where the route
  levels for less
- Sniper bets on the lower of market and region sales, so a realm market far over what
  sells no longer makes a big deal
- Picking a row in the Meionomics tab opens its price history beside the AH
- Patterns the game hadn't loaded yet show their names instead of "item 1234"
- The AH tab's status line no longer runs under the buttons; hover a cut one to read it all

## 1.3.0

- Flips (`/meio flips`): crafting chains that make money, using every character's recipes:
  materials bought or crafted the cheapest way, the result sold, vendored or disenchanted,
  ranked by profit a day
- Sniper in the AH tab, and deal alarms (`/meio snipe`): items under a share of market,
  under vendor price or under your own max price, with a sound and a raid warning
- A few stray cheap listings no longer set an item's price
- New patterns worth learning come as one chat list per scan, best first, in a chat tab
  named Meionomics if you have one
- Sell junk never sells gear, and follows Meio Bags' junk and keep lists
- Shopping: buying part of a listing leaves the rest of it to buy
- Working Overtime: each character's own bonus when viewing an alt's professions
- Fixed an error at vendors inside dungeons
- Sell tab: a price box you clear to retype stays clear while searches answer
- Sell tab: the next bag of an item gets the price you just posted it at, until you post at
  the suggested price or close the AH; a row you pick from the list keeps its price
- New logo

## 1.2.0

- Meionomics tab in the Auction House: Browse (every auction with its seller, % of market,
  deals below market or vendor price), Patterns (recipes up now, worth learning or not),
  Sell (your bag items worth posting, one key press per post), Shopping (buys what the craft
  queue still needs) and BiS upgrades (gear that beats what you wear, with Forever Leveling
  BiS)
- Sells in a day: a posting price that still sells within a day, learnt from your own posts
- Worth window: what every character's bags, bank, gear, mail and auctions are worth
  (`/meio worth`)
- Merchant buttons: buy the craft queue's materials a vendor sells, sell junk
- Working Overtime: skill-up chances and routes count the Legacy talent (`/meio legacy`)
- Key bindings: craft next, craft one, open the panel, post the next Sell row
- `/meio tooltips off` (or Settings) leaves item and trainer tooltips alone
- TSM fix 12 (Enchanting window) removed: TSM fixed it

## 1.1.0

- Queue uses materials you hold first, Margin column, crafted item tooltip beside recipes

## 1.0.0

- First release: crafting profit, skill-up routes and prices for WoW Forever
