# frozen_string_literal: true

require 'logger'
require 'tmpdir'

# Avoid polluting user's real ~/.bc during test runs
$log ||= Logger.new(File::NULL)

require_relative '../lib/bilibili_console/util/bilibili_utils'
require_relative '../lib/bilibili_console/download_task'
require_relative '../lib/bilibili_console/http/http'
require_relative '../lib/bilibili_console/local_player'

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.order = :random
  Kernel.srand config.seed
end
