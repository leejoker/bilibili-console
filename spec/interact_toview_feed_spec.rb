# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/bangumi'
require_relative '../lib/bilibili_console/feed'
require_relative '../lib/bilibili_console/interact'
require_relative '../lib/bilibili_console/toview'

RSpec.describe Bilibili::Interact do
  subject(:interact) { described_class.new }

  before do
    interact.cookies = { 'bili_jct' => 'csrf_tok' }
    allow(interact).to receive(:post_form_jsona).and_return({ ok: true })
  end

  it 'posts like and unlike with csrf' do
    interact.like('BV1xx')
    expect(interact).to have_received(:post_form_jsona).with(
      Bilibili::Api::Interact::LIKE, {}, { bvid: 'BV1xx', like: 1, csrf: 'csrf_tok' }
    )

    interact.like('BV1xx', undo: true)
    expect(interact).to have_received(:post_form_jsona).with(
      Bilibili::Api::Interact::LIKE, {}, { bvid: 'BV1xx', like: 2, csrf: 'csrf_tok' }
    )
  end

  it 'clamps coin count to 1 or 2 and forwards select_like' do
    interact.coin('BV1xx', num: 2, select_like: true)
    expect(interact).to have_received(:post_form_jsona).with(
      Bilibili::Api::Interact::COIN, {}, { bvid: 'BV1xx', multiply: 2, select_like: 1, csrf: 'csrf_tok' }
    )
  end

  it 'posts triple, share, and queries exp_reward' do
    interact.triple('BV1xx')
    expect(interact).to have_received(:post_form_jsona).with(
      Bilibili::Api::Interact::TRIPLE, {}, { bvid: 'BV1xx', csrf: 'csrf_tok' }
    )

    interact.share('BV1xx')
    expect(interact).to have_received(:post_form_jsona).with(
      Bilibili::Api::Interact::SHARE, {}, { bvid: 'BV1xx', csrf: 'csrf_tok' }
    )

    allow(interact).to receive(:get_jsona).with(Bilibili::Api::Interact::EXP_REWARD).and_return({ login: true })
    expect(interact.exp_reward).to eq({ login: true })
  end
end

RSpec.describe Bilibili::Toview do
  subject(:toview) { described_class.new }

  before do
    toview.cookies = { 'bili_jct' => 'csrf_tok' }
  end

  it 'lists, adds, removes, and clears watch-later entries' do
    allow(toview).to receive(:get_jsona).with(Bilibili::Api::Toview::LIST).and_return(
      { list: [{ aid: 10, bvid: 'BV1aa', title: 'Watch', owner: { name: 'UP' }, duration: 90, progress: 0, cid: 20 }] }
    )
    items = toview.list
    expect(items.size).to eq(1)
    expect(items.first.bvid).to eq('BV1aa')

    allow(toview).to receive(:post_form_jsona).and_return({})
    toview.add('BV1aa')
    expect(toview).to have_received(:post_form_jsona).with(
      Bilibili::Api::Toview::ADD, {}, { bvid: 'BV1aa', csrf: 'csrf_tok' }
    )

    toview.remove(viewed: true)
    expect(toview).to have_received(:post_form_jsona).with(
      Bilibili::Api::Toview::DEL, {}, { csrf: 'csrf_tok', viewed: 'true' }
    )

    toview.clear
    expect(toview).to have_received(:post_form_jsona).with(
      Bilibili::Api::Toview::CLEAR, {}, { csrf: 'csrf_tok' }
    )
  end

  it 'validates id on add and aid/viewed on remove' do
    expect { toview.add('invalid') }.to raise_error(ArgumentError, /无效的视频 ID/)
    expect { toview.remove }.to raise_error(ArgumentError, /aid/)
  end
end

RSpec.describe Bilibili::Feed do
  subject(:feed) { described_class.new }

  it 'queries WBI feed endpoint and normalizes unknown types to video' do
    allow(feed).to receive(:get_jsona_wbi).and_return(
      {
        items: [{ id_str: '1', type: 'DYNAMIC_TYPE_AV',
                  modules: { module_author: { name: 'UP', mid: 7, pub_time: '刚刚' },
                             module_dynamic: { major: { archive: { bvid: 'BV1zz', title: 'Dyn', desc: 'D' } } } } }],
        offset: 'cursor_2',
        has_more: true
      }
    )

    res = feed.list(type: 'unknown', page: 2, offset: 'cursor_1')
    expect(feed).to have_received(:get_jsona_wbi).with(
      Bilibili::Api::Feed::ALL, { type: 'video', page: 2, offset: 'cursor_1' }
    )
    expect(res[:items].first.bvid).to eq('BV1zz')
    expect(res[:has_more]).to be(true)
  end

  it 'walks offsets automatically when page > 1 without an explicit offset' do
    allow(feed).to receive(:get_jsona_wbi).with(
      Bilibili::Api::Feed::ALL, { type: 'video', page: 1 }
    ).and_return({
                   items: [{ id_str: '1', type: 'DYNAMIC_TYPE_AV',
                             modules: { module_author: { name: 'UP1', mid: 1, pub_time: '1m' },
                                        module_dynamic: { major: { archive: { bvid: 'BV1p1', title: 'P1', desc: '' } } } } }],
                   offset: 'cursor_2',
                   has_more: true
                 })
    allow(feed).to receive(:get_jsona_wbi).with(
      Bilibili::Api::Feed::ALL, { type: 'video', page: 2, offset: 'cursor_2' }
    ).and_return({
                   items: [{ id_str: '2', type: 'DYNAMIC_TYPE_AV',
                             modules: { module_author: { name: 'UP2', mid: 2, pub_time: '2m' },
                                        module_dynamic: { major: { archive: { bvid: 'BV1p2', title: 'P2', desc: '' } } } } }],
                   offset: 'cursor_3',
                   has_more: true
                 })

    res = feed.list(type: 'video', page: 2)
    expect(res[:items].first.bvid).to eq('BV1p2')
    expect(res[:offset]).to eq('cursor_3')
  end

  it 'returns empty items when requested page exceeds available pages' do
    allow(feed).to receive(:get_jsona_wbi).with(
      Bilibili::Api::Feed::ALL, { type: 'video', page: 1 }
    ).and_return({ items: [], offset: '', has_more: false })

    res = feed.list(type: 'video', page: 3)
    expect(res).to eq({ items: [], offset: '', has_more: false })
  end
end

RSpec.describe Bilibili::Bangumi do
  subject(:bangumi) { described_class.new }

  let(:season_payload) do
    {
      season_id: 25_739,
      title: 'Slime',
      evaluate: 'desc',
      total: 2,
      episodes: [
        { id: 250_460, cid: 57_467_566, bvid: 'BV1YW', title: '1', long_title: 'EP1', badge: '' },
        { id: 250_461, cid: 58_591_077, bvid: 'BV1GW', title: '2', long_title: 'EP2', badge: '会员' }
      ]
    }
  end

  it 'resolves season_info and play_url for DASH and audio_only' do
    allow(bangumi).to receive(:get_jsona).with("#{Bilibili::Api::Bangumi::SEASON}?ep_id=250461")
                                         .and_return(season_payload)
    allow(bangumi).to receive(:get_jsona).with(
      "#{Bilibili::Api::Bangumi::PLAY_URL}?ep_id=250461&cid=58591077&qn=64&fnval=#{described_class::DASH_FNVAL}&fnver=0&fourk=1"
    ).and_return(
      {
        dash: {
          video: [{ id: 64, codecid: 7, codecs: 'avc1', base_url: 'https://upos-sz-mirrorcos.bilivideo.com/v.m4s' }],
          audio: [{ id: 30_280, codecs: 'mp4a.40.2', bandwidth: 192_000, base_url: 'https://upos-sz-mirrorcos.bilivideo.com/a.m4s' }]
        }
      }
    )

    res = bangumi.play_url('ep250461', qn: '720', audio_only: true)
    expect(res[:ep_id]).to eq(250_461)
    expect(res[:audio_only]).to be(true)
    expect(res[:url]).to eq('https://upos-sz-mirrorcos.bilivideo.com/a.m4s')
    expect(res[:audio_url]).to be_nil
  end

  it 'raises on invalid bangumi id' do
    expect { bangumi.season_info('BV1xx') }.to raise_error(ArgumentError, /无效的番剧 ID/)
  end
end
