require "rails_helper"
require "resilient_file_store"
require "tmpdir"

RSpec.describe ResilientFileStore do
  around do |example|
    Dir.mktmpdir { |directory| @directory = directory; example.run }
  end

  let(:store) { described_class.new(@directory) }

  it "keeps a writer's destination directory when invalidating the previous entry" do
    store.write("shared", "old")
    allow(File).to receive(:atomic_write).and_wrap_original do |original, *args, &block|
      store.delete("shared") # deletion between mkdir and atomic rename
      original.call(*args, &block)
    end
    expect { store.write("shared", "new") }.not_to raise_error
    expect(store.read("shared")).to eq("new")
  end

  it "returns the already computed fetch result if an explicit clear races with a write" do
    allow(File).to receive(:atomic_write).and_raise(Errno::ENOENT)
    computations = 0
    expect(store.fetch("shared") { computations += 1; "result" }).to eq("result")
    expect(computations).to eq(1)
  end

  it "does not suppress exceptions from the computation" do
    expect { store.fetch("shared") { raise Errno::ENOENT } }.to raise_error(Errno::ENOENT)
  end
end
