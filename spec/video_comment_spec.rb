# frozen_string_literal: true

require 'spec_helper'
require_relative '../lib/bilibili_console/video_comment'

RSpec.describe Bilibili::Comment do
  subject(:comment) { described_class.new }

  before do
    comment.cookies = { 'bili_jct' => 'test_csrf_token' }
  end

  describe '#resolve_oid' do
    it 'accepts numeric oid and av ids directly' do
      expect(comment.resolve_oid('170001')).to eq('170001')
      expect(comment.resolve_oid('av170001')).to eq('170001')
    end

    it 'resolves BV id to numeric aid via VIDEO_INFO' do
      allow(comment).to receive(:get_jsona)
        .with("#{Bilibili::Api::Video::VIDEO_INFO}?bvid=BV1zL411L75A")
        .and_return({ aid: 465_278_740 })

      expect(comment.resolve_oid('BV1zL411L75A')).to eq('465278740')
    end
  end

  describe '#comment_list' do
    it 'requests COMMENT_REPLY when :root is provided' do
      allow(comment).to receive(:get_jsona).and_return({
                                                         replies: [{ rpid: 222, oid: 465_278_740, type: 1, mid: 1,
                                                                     root: 111, ctime: 1000,
                                                                     member: { mid: 1, uname: 'u', avatar: '',
                                                                               level_info: { current_level: 5 } },
                                                                     content: { message: 'sub reply', pictures: nil } }]
                                                       })

      page = comment.comment_list({ oid: 'av465278740', type: 1, root: '111', page: 2 })
      expect(comment).to have_received(:get_jsona).with(
        "#{Bilibili::Api::Comment::COMMENT_REPLY}?type=1&oid=465278740&root=111&pn=2"
      )
      expect(page.replies.size).to eq(1)
      expect(page.replies.first.to_h[:content][:message]).to eq('sub reply')
    end
  end

  describe '#add, #like, #delete' do
    it 'validates required arguments' do
      expect { comment.add('av1', '   ') }.to raise_error(ArgumentError, /不能为空/)
      expect { comment.like('av1', '') }.to raise_error(ArgumentError, /rpid/)
      expect { comment.delete('av1', nil) }.to raise_error(ArgumentError, /rpid/)
    end

    it 'submits reply with csrf, root, and parent' do
      allow(comment).to receive(:post_form_jsona).and_return({ rpid: 999 })

      res = comment.add('av170001', 'nice video', root: '100', parent: '101')
      expect(res).to eq({ rpid: 999 })
      expect(comment).to have_received(:post_form_jsona).with(
        Bilibili::Api::Comment::COMMENT_ADD,
        {},
        { type: 1, oid: '170001', message: 'nice video', plat: 1, csrf: 'test_csrf_token', root: '100', parent: '101' }
      )
    end

    it 'likes, unlikes, and deletes comments with csrf' do
      allow(comment).to receive(:post_form_jsona).and_return({})

      comment.like('av170001', '555')
      expect(comment).to have_received(:post_form_jsona).with(
        Bilibili::Api::Comment::COMMENT_ACTION,
        {},
        { type: 1, oid: '170001', rpid: '555', action: 1, csrf: 'test_csrf_token' }
      )

      comment.like('av170001', '555', undo: true)
      expect(comment).to have_received(:post_form_jsona).with(
        Bilibili::Api::Comment::COMMENT_ACTION,
        {},
        { type: 1, oid: '170001', rpid: '555', action: 0, csrf: 'test_csrf_token' }
      )

      comment.delete('av170001', '555')
      expect(comment).to have_received(:post_form_jsona).with(
        Bilibili::Api::Comment::COMMENT_DEL,
        {},
        { type: 1, oid: '170001', rpid: '555', csrf: 'test_csrf_token' }
      )
    end
  end
end
