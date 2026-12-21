# Addon audit

The load fixture evaluates TOC chunks with simulated APIs. It cannot verify rendering, server delivery or persistence. Each row identifies a source entry point or responsibility for inspection. Unless listed below, behavior beyond loading remains unverified.

| Module | Source landmark |
|---|---|
| BigBook.lua | Say, Trim, CleanField |
| Guild/Core/API.lua | Report, ns.DisplayName, ns.RedrawNames |
| Guild/Core/Activity.lua | Activity.SetDayShift, Activity.Day, Noon |
| Guild/Core/Anon.lua | Hash, Anon.Enable, Anon.Name |
| Guild/Core/Asks.lua | Asks.New, Asks.Caller, Asks.NoteOther |
| Guild/Core/Away.lua | Newest, Away.Summary, Away.TopZone |
| Guild/Core/Bank.lua | Bank.Unlimited, Bank.Get, Bank.ItemOf |
| Guild/Core/Blacklist.lua | Blacklist.Tag, Blacklist.Book, Blacklist.IsLive |
| Guild/Core/Census.lua | Census.DaysOffline, Census.IsActive, Census.Bracket |
| Guild/Core/Columns.lua | Columns.Width, Columns.Order, Columns.Arrange |
| Guild/Core/Cooldowns.lua | IsId, Cooldowns.Watched, Cooldowns.Real |
| Guild/Core/Ding.lua | Ding.Find, Ding.Missed, Ding.Keep |
| Guild/Core/EventHint.lua | EventHint.Clean, EventHint.Validate, EventHint.Build |
| Guild/Core/EventRoles.lua | Name, EventRoles.StampOf, EventRoles.Validate |
| Guild/Core/Events.lua | Events.TypeOf, Events.EnumOf, Days |
| Guild/Core/FameStandard.lua | KnownPage, Number, ShortText |
| Guild/Core/Family.lua | PrefixKind, Family.Validate, Family.Wire |
| Guild/Core/Gear.lua | IsInt, IsId, Bonuses |
| Guild/Core/Grid.lua | Overlap, Grid.Fits, Grid.Rows |
| Guild/Core/GuildLog.lua | GuildLog.Group, GuildLog.Color, GuildLog.Counts |
| Guild/Core/Init.lua | ScheduleTradeScan, OnGuildChat, PerfCommand |
| Guild/Core/Manage.lua | Manage.Rights, Manage.Command, Manage.NewBatch |
| Guild/Core/MyNotes.lua | MyNotes.Clean, MyNotes.Get, MyNotes.Set |
| Guild/Core/Names.lua | CodePoints, Utf8, LowerCodePoint |
| Guild/Core/News.lua | News.Book, Text, Integer |
| Guild/Core/Perf.lua | Clock, Perf.Memory, Perf.Add |
| Guild/Core/Professions.lua | Int, Professions.ValidateRecord, Professions.Merge |
| Guild/Core/Protocol.lua | Protocol.Deflate, Protocol.Encode, Protocol.Decode |
| Guild/Core/Runtime.lua | ns.Now, ns.DB, ns.Settings |
| Guild/Core/Search.lua | Search.Normalize, Search.FormatToPattern, Contains |
| Guild/Core/ShotRun.lua | ShotRun.Start, ShotRun.Next, ShotRun.Stale |
| Guild/Core/Specs.lua | Specs.Detect, Specs.FromSpells, Specs.FromBook |
| Guild/Core/StatWeights.lua | StatWeights.IsTank, StatWeights.For |
| Guild/Core/Stats.lua | Stats.PvpRank, Stats.SetFaction, Stats.DungeonBands |
| Guild/Core/Store.lua | Store.Init, Store.MergeGuild, Store.Guild |
| Guild/Core/Stress.lua | Suffix, FakeName, Stress.Guid |
| Guild/Core/TalentTreeNames.lua | chunk initialization |
| Guild/Core/Talents.lua | IsInt, IsPoints, Talents.TabPoints |
| Guild/Core/Tenure.lua | Tenure.Day, IsDay, Tenure.Book |
| Guild/Core/Upgrades.lua | IsId, Upgrades.Wearable, Upgrades.Learn |
| Guild/Game/Activity.lua | Date, SetDayShift, Away |
| Guild/Game/Away.lua | GameAway.Summary, GameAway.Text, ShowWindow |
| Guild/Game/Bank.lua | G, MaxTabs, NumTabs |
| Guild/Game/Blacklist.lua | IsProtected, GameBlacklist.Ctx, GameBlacklist.IsProtected |
| Guild/Game/Chat.lua | Push, ClassOfGuid, SystemPatterns |
| Guild/Game/Communities.lua | GuildType, Lower, Text |
| Guild/Game/Cooldowns.lua | Learned, GameCooldowns.Book, Remaining |
| Guild/Game/CpuProbe.lua | LastTime, NamedVisible, Report |
| Guild/Game/Creator.lua | OnTooltip, Creator.HookTooltip |
| Guild/Game/Ding.lua | Max, Announce, GameDing.ForgetSession |
| Guild/Game/Events.lua | Trace, Cal, Clock |
| Guild/Game/Gear.lua | BooksChanged, ItemInfoFunction, PickInfo |
| Guild/Game/GearProbe.lua | Say, Call, Model |
| Guild/Game/Harvest.lua | Harvest.IsRunning, Harvest.Current, Harvest.Progress |
| Guild/Game/ModelPool.lua | Key, ModelPool.Prefer, ModelPool.Get |
| Guild/Game/News.lua | Book, PlaceName, ReadPlaceNames |
| Guild/Game/Prices.lua | G, Auctionator, TSM |
| Guild/Game/Roster.lua | RequestFn, Send, Roster.Request |
| Guild/Game/Stats.lua | Log, GameDate, Fire |
| Guild/Game/Sync.lua | Saw, SentSince, Sync.Register |
| Guild/Game/Talents.lua | Locale, ClassicTabs, Api |
| Guild/Game/TradeSkill.lua | SpellName, SkillByName, TradeSkill.RecipeName |
| Guild/Libs/LibDeflate/LibDeflate.lua | LibDeflate:Adler32, IsEqualAdler32, LibDeflate:CreateDictionary |
| Guild/Libs/json/json.lua | escape_char, encode_nil, encode_table |
| Guild/Locales/Locales.lua | Locale.Languages, Known, Locale.Resolve |
| Guild/Locales/deDE.lua | chunk initialization |
| Guild/Locales/enUS.lua | chunk initialization |
| Guild/Locales/esES.lua | chunk initialization |
| Guild/Locales/frFR.lua | chunk initialization |
| Guild/Locales/koKR.lua | chunk initialization |
| Guild/Locales/ptBR.lua | chunk initialization |
| Guild/Locales/ruRU.lua | chunk initialization |
| Guild/Locales/ukUA.lua | chunk initialization |
| Guild/UI/Away.lua | AwayInk, Ago, NameText |
| Guild/UI/BankContents.lua | BankTint, ItemName, SinceText |
| Guild/UI/BankWidgets.lua | BankTint, UI.BankWidgets, Rank |
| Guild/UI/Board.lua | BoardInk, UI.Board, Least |
| Guild/UI/CharacterPage.lua | CharInk, CharRetint, SlotName |
| Guild/UI/ChatTimeline.lua | Offset, MaxOffset, VisibleLines |
| Guild/UI/Commands.lua | BlizzardInviteButton, Selected, ClubEntry |
| Guild/UI/Ding.lua | Large, Fade, Square |
| Guild/UI/FamePicker.lua | PageOf, Index, Saved |
| Guild/UI/Gamepad.lua | Api, Direction, Pad.CanMark |
| Guild/UI/Main.lua | UI.RegisterTab, UI.StartTab, UI.SelectTabLater |
| Guild/UI/Notes.lua | Host, Part, MemberList |
| Guild/UI/OlyStats.lua | Heading, Accent, BarFill |
| Guild/UI/Options.lua | OptHeadingRGB, OptInk, OptTrack |
| Guild/UI/OverviewEndgame.lua | Decimal, Whole, Change |
| Guild/UI/Popups.lua | PopInk, UI.ProfLevel, SpecId |
| Guild/UI/ScorePanel.lua | BucketColor, Number, Weekly |
| Guild/UI/Shots.lua | Tab, Fame, Options |
| Guild/UI/Skin.lua | Paint, Skin.Active, OlyWidgets |
| Guild/UI/TabBank.lua | BankTint, UI.BankSetting, UI.SetBankSetting |
| Guild/UI/TabBlacklist.lua | LevelLook, BlInk, ClassIcon |
| Guild/UI/TabChat.lua | ChatColor, OlyHex, SpeakerRank |
| Guild/UI/TabCommunities.lua | CommInk, CommHex, ChatColor |
| Guild/UI/TabEvents.lua | Rgb, TypeMark, Icon |
| Guild/UI/TabFame.lua | FameInk, FameSet, UI.PvpRankIcon |
| Guild/UI/TabInfo.lua | ModeHex, Retint, EventLines |
| Guild/UI/TabMembers.lua | MemberInk, ColumnOff, SavedColumns |
| Guild/UI/TabOverview.lua | ClassLabel, HeadingRGB, SoftRGB |
| Guild/UI/TabProfessions.lua | ProfInk, ProfHex, SourceText |
| Guild/UI/TabRanks.lua | RankInk, Ranks, Permissions |
| Guild/UI/Widgets.lua | works, W.InkRGB, OlyHover |
| KoS.lua | Secret, Ask, Num |
| RankDragons.lua | Secret, InCombat, Now |
| Recruit.lua | SafeText, CharKey, EnsureDB |
| Shell.lua | OfficersRefreshSoon, KosEnabled, SetKosEnabled |
| Whitepaper.lua | normPath, fontWorks, pick |

## Exercised behavior and gaps

addon-load drives simulated events and captures warnings, sounds and sends. forever-map checks coordinate conversion. rank-roster covers departure, ambiguity, normalized overwrite and repeated refresh. raid covers Core Names, EventRoles and Gear with an injected permission callback and scheduled cache change. The callback bypasses real calendar permissions. The synthetic cache does not exercise Game/Gear listeners. See performance.md for pure function probes. The supplied seed, original scenario list and other discovery findings were unavailable for comparison.

## Follow-up A · BigBook replay

Planning reproduced an older forgiveness removing a newer report. In an isolated guild fixture apply a report at T2 then replay forgiveness at T1. Check the report before and after reload. Decide timestamp ordering and equal-time semantics before changing merge behavior. Risk is lost moderation history.

## Follow-up B · gear privacy

Planning reproduced delivery to the sender after opt-out. Queue personal gear with sharing on, disable sharing, drain timers and inspect captured payloads. Review cancellation and a final permission check at dispatch, including retries. Treat queued data as potentially exposed until resolved. Neither issue is fixed here.
