# frozen_string_literal: true

# Copyright (c) 2021 leejoker
#
# This software is released under the MIT License.
# https://opensource.org/licenses/MIT

# bilibili base
module Bilibili
  # bilibili record class meta base
  class BiliBliliRecordBase
    def initialize(json)
      hash = {}
      if json.is_a?(Hash)
        public_methods(false).filter { |m| m.to_s.index('=').nil? }.each do |method|
          next if json[method.to_s.to_sym].nil?

          value = method(:"#{method}=").call(json[method.to_s.to_sym])
          hash.merge!({ method.to_s => value })
        end
      end

      BiliBliliRecordBase.define_method('to_json') do |*opt|
        hash.to_json(*opt)
      end
    end
  end
end
