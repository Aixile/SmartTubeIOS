enum AccessibilityID {
    enum Search {
        static let bar = "search.bar"
        static let clear = "search.clearButton"
        static let filters = "search.filterButton"
        static let filterPanel = "search.filterSheet"
        static let applyFilters = "search.filters.apply"
        static let results = "search.results"
        static let suggestions = "search.suggestionsContainer"
        static func suggestion(_ term: String) -> String { "search.suggestion.\(term)" }
        static func history(_ term: String) -> String { "search.history.\(term)" }
    }
    enum Comments {
        static let top = "comments.sort.top"
        static let newest = "comments.sort.newest"
        static let parent = "comments.parent"
        static let loadMore = "comments.loadMore"
        static let retry = "comments.retry"
    }
    enum TVPlayerOptions {
        static let returnToVideo = "player.channel.returnToVideo"
        static let automaticChoice = "auto"
        static let offChoice = "off"
        static let menu = "player.moreMenu"
        static let quality = "player.qualityPicker"
        static let speed = "player.speedPicker"
        static let sleepTimer = "player.sleepTimerPicker"
        static let captions = "player.captionPicker"
        static let audio = "player.audioTrackPicker"
        static let description = "player.descriptionPanel"
        static let comments = "player.commentsPanel"
        static func row(_ name: String) -> String {
            name == "statsForNerds" ? "\(menu).statsForNerds" : "\(menu).\(name)Row"
        }
        static func back(_ panel: String, root: Bool) -> String { root ? "\(menu).cancel" : "\(panel).back" }
        static func scroll(_ panel: String) -> String { "\(panel).scrollView" }
        static func choice(_ panel: String, _ id: String) -> String {
            if panel == captions, id != offChoice { return "\(panel).track.\(id)" }
            if panel == audio, id != automaticChoice { return "\(panel).track.\(id)" }
            return "\(panel).\(id)"
        }
    }

    enum TVBrowse {
        static let sidebar = "tvBrowse.sidebar"
        static let region = "tvBrowse.region"
        static let shelves = "tvBrowse.shelves"
        static let refresh = "tvBrowse.refresh"
        static let loadMore = "tvBrowse.loadMore"
        static func shelfMore(_ id: String) -> String { "tvBrowse.shelfMore.\(id)" }
        static func destination(_ id: String) -> String { "tvBrowse.destination.\(id)" }
    }
    enum History {
        static let sync = "history.sync"
    }
    enum TVSubscriptions {
        static let view = "subscriptions.tv"
        static let channels = "subscriptions.tv.channels"
        static let videos = "subscriptions.tv.videos"
        static let search = "subscriptions.tv.search"
        static let openChannel = "subscriptions.tv.openChannel"
        static func channel(_ id: String) -> String { "subscriptions.tv.channel.\(id)" }
    }
    enum TVSettings {
        static let view = "settings.tv"
        static let categories = "settings.tv.categories"
        static func category(_ name: String) -> String { "settings.tv.category.\(name)" }
        static func row(_ name: String) -> String { "settings.tv.row.\(name)" }
        static func picker(_ name: String) -> String { "settings.tv.picker.\(name)" }
    }

    enum Settings {
        static let captionsByDefault = "settings.captionsByDefaultToggle"
        static let originalTitles = "settings.preferOriginalTitlesToggle"
    }

    enum VideoCard {
        static let title = "video.card.title"
        static let channel = "video.card.channelName"
        static let viewCount = "video.card.viewCount"
        static let uploadTime = "video.card.uploadTime"
    }

    enum MiniPlayer {
        static let window = "miniPlayer.bar"
        static let expand = "miniPlayer.expandButton"
        static let playPause = "miniPlayer.playPauseButton"
        static let close = "miniPlayer.closeButton"
        static let webWindow = "tosPlayer.miniPlayerBar"
        static let webExpand = "tosPlayer.miniPlayer.expandButton"
        static let webPlayPause = "tosPlayer.miniPlayer.playPauseButton"
        static let webClose = "tosPlayer.miniPlayer.closeButton"
    }

    enum Player {
        static let captionCue = "player.captionCue"
        static let toggleCaptions = "player.toggleCaptionsButton"
        static let descriptionShortcut = "player.descriptionButton"
        static let commentsShortcut = "player.commentsButton"
        static func comment(_ id: String) -> String { "player.comment.\(id)" }
        static let skipSegment = "player.skipSegment"
        static let rotateOrientation = "player.rotateOrientationButton"
        static let currentTime = "player.currentTimeLabel"
        static let duration = "player.durationLabel"
        static let previousChapter = "player.prevChapterBtn"
        static let nextChapter = "player.nextChapterBtn"
        static let channel = "player.channelName"
        static let publicationDate = "player.publicationDate"
        static let viewCount = "player.viewCount"
        static let audioPreference = "settings.preferredAudioLanguageRow"
        static let previousVideo = "player.prevBtn"
        static let nextVideo = "player.nextBtn"
        static let webPreviousVideo = "tosPlayer.previousButton"
        static let webNextVideo = "tosPlayer.nextButton"
    }

    enum Channel {
        static let contentMenu = "channel.contentMenu"
        static let browseHeader = "channel.browseHeader"
        static let resultCount = "channel.resultCount"
        static let filterSummary = "channel.filterSummary"
        static let searchButton = "channel.searchButton"
        static let clearSearch = "channel.clearSearch"
        static let sortMenu = "channel.sortMenu"
        static let view = "channel.view"
        static let title = "channel.title"
        static let subscribers = "channel.subscribers"
        static let header = "channel.header"
        static let videoGrid = "channel.videoGrid"
        static let followButton = "channel.followButton"
        static let sponsorBlockButton = "channel.sponsorBlockButton"
        static let search = "channel.search"
        static let filtersButton = "channel.filtersButton"
        static let filtersSheet = "channel.filtersSheet"
        static let filtersDone = "channel.filtersDone"
        static let kind = "channel.filterPicker"
        static let access = "channel.access"
        static let watchStatus = "channel.watchStatus"
        static let duration = "channel.duration"
        static let sort = "channel.sort"
        static let reset = "channel.resetFilters"
        static let loadMore = "channel.loadMore"
        static func membersBadge(_ id: String) -> String { "video.membersOnly.\(id)" }
        static func videoCard(_ id: String) -> String { "video.card.\(id)" }
    }

    enum Home {
        static let loadMore = "home.loadMore"
        static let topicLoadMore = "home.topic.loadMore"
        static let header = "home.chipBar"
        static let feedMenu = "home.feedMenu"
        static let groupingMenu = "home.groupingMenu"
        static let groupingPicker = "home.groupingPicker"
        static let filtersButton = "home.filtersButton"
        static let filtersSheet = "home.filtersSheet"
        static let filtersDone = "home.filtersDone"
        static let filterSearch = "home.filterSearch"
        static let filterKind = "home.filterKind"
        static let filterDuration = "home.filterDuration"
        static let filterWatchStatus = "home.filterWatchStatus"
        static let filterUploadDate = "home.filterUploadDate"
        static let filterSort = "home.filterSort"
        static let filterReset = "home.filterReset"
        static let filterSummary = "home.filterSummary"
        static let filteredFeed = "home.filteredFeed"
        static let filteredLoadMore = "home.filteredLoadMore"
        static let topicBar = "home.topicBar"
        static let topicFeed = "home.topicFeed"
        static let allTopics = "home.topic.all"
        static let topicRetry = "home.topic.retry"
        static let scrollFeed = "home.scrollFeed"
        static let topicPickerButton = "home.topicPickerButton"
        static let topicPicker = "home.topicPicker"
        static let topicSearch = "home.topicSearch"
        static let topicPickerDone = "home.topicPickerDone"
        static func topicChoice(_ id: String) -> String { "home.topicChoice.\(id)" }
        static func topic(_ id: String) -> String { "home.topic.\(id)" }
    }

    enum FeedCountry {
        static let button = "feedCountry.button"
        static let picker = "feedCountry.picker"
        static let search = "feedCountry.search"
        static let done = "feedCountry.done"
        static func country(_ code: String) -> String { "feedCountry.\(code)" }
    }
}
