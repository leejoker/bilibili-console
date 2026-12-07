# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

require_relative 'api'
require_relative 'base/base'
require_relative 'util/bilibili_utils'

module Bilibili
  # Video interactions (like / coin / triple) and daily main-site experience tasks
  class Interact < BilibiliBase
    def like(bvid, undo: false)
      params = { bvid: bvid.to_s, like: undo ? 2 : 1, csrf: csrf_token }
      post_form_jsona(Api::Interact::LIKE, {}, params)
    end

    def coin(bvid, num: 1, select_like: false)
      multiply = num.to_i == 2 ? 2 : 1
      params = {
        bvid: bvid.to_s,
        multiply: multiply,
        select_like: select_like ? 1 : 0,
        csrf: csrf_token
      }
      post_form_jsona(Api::Interact::COIN, {}, params)
    end

    def triple(bvid)
      params = { bvid: bvid.to_s, csrf: csrf_token }
      post_form_jsona(Api::Interact::TRIPLE, {}, params)
    end

    def share(bvid)
      params = { bvid: bvid.to_s, csrf: csrf_token }
      post_form_jsona(Api::Interact::SHARE, {}, params)
    end

    def exp_reward
      get_jsona(Api::Interact::EXP_REWARD)
    end
  end
end
