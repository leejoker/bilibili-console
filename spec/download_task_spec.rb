# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Bilibili::DownloadTask do
  subject(:task) do
    described_class.new(
      id: 'task-1',
      bvid: 'BV1zL411L75A',
      title: 'Test Video',
      qn: '720',
      dir: '/tmp/downloads',
      segments: [
        { name: 'p1', url: 'https://example.com/1', status: 'done', size: 100, total_size: 100 },
        { name: 'p2', url: 'https://example.com/2', status: 'failed', error: 'timeout' },
        { name: 'p3', url: 'https://example.com/3' }
      ]
    )
  end

  it 'normalizes defaults and counts segment states accurately' do
    expect(task.status).to eq('pending')
    expect(task).to be_open
    expect(task).not_to be_done
    expect(task.total).to eq(3)
    expect(task.done_count).to eq(1)
    expect(task.failed_count).to eq(1)
    expect(task.pending_segments.map { |s| s[:name] }).to eq(%w[p2 p3])
  end

  it 'reports done? when status is done' do
    task.status = 'done'
    expect(task).to be_done
    expect(task).not_to be_open
  end

  it 'serializes to a hash with expected keys' do
    hash = task.to_h
    expect(hash[:id]).to eq('task-1')
    expect(hash[:bvid]).to eq('BV1zL411L75A')
    expect(hash[:segments].size).to eq(3)
  end
end

RSpec.describe Bilibili::TaskStore do
  around do |example|
    Dir.mktmpdir do |dir|
      @store_path = File.join(dir, 'tasks.json')
      example.run
    end
  end

  let(:store) { described_class.new(@store_path) }

  it 'saves, finds, updates and deletes tasks safely' do
    t1 = Bilibili::DownloadTask.new(id: '1', bvid: 'BV111', status: 'paused', updated_at: 100)
    t2 = Bilibili::DownloadTask.new(id: '2', bvid: 'BV111', status: 'running', updated_at: 200)
    t3 = Bilibili::DownloadTask.new(id: '3', bvid: 'BV111', status: 'done', updated_at: 300)

    store.save(t1)
    store.save(t2)
    store.save(t3)

    expect(store.all.size).to eq(3)
    expect(store.find('2').status).to eq('running')
    expect(store.find_open_by_bvid('BV111').id).to eq('2')

    removed = store.delete('2')
    expect(removed.id).to eq('2')
    expect(store.find('2')).to be_nil
    expect(store.all.size).to eq(2)
  end

  it 'returns empty list when tasks file contains invalid JSON' do
    File.write(@store_path, '{corrupt json')
    expect(store.all).to eq([])
  end
end

RSpec.describe Bilibili::DownloadTaskRunner do
  around do |example|
    Dir.mktmpdir do |dir|
      @tmp_dir = dir
      example.run
    end
  end

  it 'downloads audio-only segment and saves .m4a when ffmpeg is absent' do
    store = Bilibili::TaskStore.new(File.join(@tmp_dir, 'tasks.json'))
    task_dir = File.join(@tmp_dir, 'BV1pod')
    task = Bilibili::DownloadTask.new(
      id: 't-pod', bvid: 'BV1pod', title: 'Pod', qn: '720', dir: task_dir, audio_only: true,
      segments: [{ name: 'ep1.audio.m4s', url: 'https://cdn/a.m4s', prefix: 'ep1', kind: 'audio' }]
    )
    video = instance_double('Video', cookie_string: 'SESSDATA=x')
    allow(video).to receive(:download) do |_url, _ua, _ref, _ck, dir, filename|
      File.write(File.join(dir, filename), 'fake-audio-bytes')
    end

    runner = described_class.new(task, store, video, workers: 1)
    allow(runner).to receive(:path_lookup).with('ffmpeg').and_return(nil)

    result = runner.run
    expect(result).to be_done
    expect(File.exist?(File.join(task_dir, 'ep1.m4a'))).to be(true)
  end

  it 'stops before downloading when task is marked canceling' do
    store = Bilibili::TaskStore.new(File.join(@tmp_dir, 'tasks.json'))
    task = Bilibili::DownloadTask.new(
      id: 't-cancel', bvid: 'BV1c', title: 'Cancel', qn: '720', dir: @tmp_dir,
      segments: [{ name: 'p1.flv', url: 'https://cdn/1.flv', prefix: 'p1', kind: 'flv' }]
    )
    store.save(task)
    video = instance_double('Video', cookie_string: '')
    allow(video).to receive(:download)

    runner = described_class.new(task, store, video, workers: 1)
    allow(store).to receive(:find).with('t-cancel').and_return(
      Bilibili::DownloadTask.new(id: 't-cancel', status: 'canceling', segments: task.segments)
    )

    result = runner.run
    expect(result.status).to eq('canceled')
    expect(video).not_to have_received(:download)
  end
end
