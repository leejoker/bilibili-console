# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

module Bilibili
  module Api
    LOGIN_HOST = 'https://passport.bilibili.com'
    API_HOST = 'https://api.bilibili.com'
    MANGA_HOST = 'https://manga.bilibili.com'

    module Login
      QRCODE = "#{LOGIN_HOST}/x/passport-login/web/qrcode/generate"
      INFO = "#{LOGIN_HOST}/x/passport-login/web/qrcode/poll"
      NAV = "#{API_HOST}/x/web-interface/nav"
    end

    module Fav
      USER_FAV_LIST = "#{API_HOST}/x/v3/fav/folder/created/list-all"
      FAV_VIDEO_LIST = "#{API_HOST}/x/v3/fav/resource/list"
    end

    module Video
      PAGE_LIST = "#{API_HOST}/x/player/pagelist"
      PLAY_URL = "#{API_HOST}/x/player/playurl"
      WBI_PLAY_URL = "#{API_HOST}/x/player/wbi/playurl"
      PLAYER_V2 = "#{API_HOST}/x/player/wbi/v2"
      DANMAKU_XML = "#{API_HOST}/x/v1/dm/list.so"
      VIDEO_INFO = "#{API_HOST}/x/web-interface/view"
    end

    module Bangumi
      SEASON = "#{API_HOST}/pgc/view/web/season"
      PLAY_URL = "#{API_HOST}/pgc/player/web/playurl"
    end

    module Feed
      ALL = "#{API_HOST}/x/polymer/web-dynamic/v1/feed/all"
    end

    module Toview
      LIST = "#{API_HOST}/x/v2/history/toview/web"
      ADD = "#{API_HOST}/x/v2/history/toview/add"
      DEL = "#{API_HOST}/x/v2/history/toview/del"
      CLEAR = "#{API_HOST}/x/v2/history/toview/clear"
    end

    module Interact
      LIKE = "#{API_HOST}/x/web-interface/archive/like"
      COIN = "#{API_HOST}/x/web-interface/coin/add"
      TRIPLE = "#{API_HOST}/x/web-interface/archive/like/triple"
      SHARE = "#{API_HOST}/x/web-interface/share/add"
      EXP_REWARD = "#{API_HOST}/x/member/web/exp/reward"
    end

    module Manga
      CHECK_IN = "#{MANGA_HOST}/twirp/activity.v1.Activity/ClockIn"
      CHECK_IN_INFO = "#{MANGA_HOST}/twirp/activity.v1.Activity/GetClockInInfo"
    end

    module Search
      TYPE = "#{API_HOST}/x/web-interface/search/type"
      WBI_TYPE = "#{API_HOST}/x/web-interface/wbi/search/type"
    end

    module History
      CURSOR = "#{API_HOST}/x/web-interface/history/cursor"
      REPORT = "#{API_HOST}/x/v2/history/report"
    end

    module Comment
      COMMENT_LAZY = "#{API_HOST}/x/v2/reply/main"
      COMMENT_REPLY = "#{API_HOST}/x/v2/reply/reply"
      COMMENT_ADD = "#{API_HOST}/x/v2/reply/add"
      COMMENT_DEL = "#{API_HOST}/x/v2/reply/del"
      COMMENT_ACTION = "#{API_HOST}/x/v2/reply/action"
    end
  end
end
