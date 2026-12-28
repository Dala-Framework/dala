defmodule Dala.MLTrainingDatasetVocabCoverageTest do
  @moduledoc false
  use ExUnit.Case, async: false
  # credo:disable-for-this-file Credo.Check.Warning.WeakAssertion

  alias Dala.ML.{Dataset, Training}
  alias Dala.ML.Text.Vocabulary

  test "dataset construction, batching, split, and normalization" do
    inputs = Nx.tensor([[1.0, 2.0], [3.0, 4.0], [5.0, 6.0], [7.0, 8.0]])
    targets = Nx.tensor([[0.0], [1.0], [0.0], [1.0]])

    ds = Dataset.new(inputs, targets)
    assert %Dataset{} = ds
    assert Dataset.num_samples(ds) == 4
    assert map_size(ds.metadata) == 0

    ds2 = Dataset.new(inputs, targets, %{source: :test})
    assert ds2.metadata.source == :test

    batches =
      Dataset.batch(ds, batch_size: 2, shuffle: false, drop_remainder: false) |> Enum.to_list()

    assert length(batches) == 2

    assert Enum.all?(batches, fn {x, y} -> is_struct(x, Nx.Tensor) and is_struct(y, Nx.Tensor) end)

    batches2 =
      Dataset.batch(ds, batch_size: 3, shuffle: true, seed: 1, drop_remainder: true)
      |> Enum.to_list()

    assert length(batches2) >= 1

    split = Dataset.split(ds, val_split: 0.25, shuffle: false)
    assert Dataset.num_samples(split.train) == 3
    assert Dataset.num_samples(split.validation) == 1
    assert split.test == nil

    split2 = Dataset.split(ds, val_split: 0.25, test_split: 0.25, shuffle: true, seed: 42)

    assert Dataset.num_samples(split2.train) + Dataset.num_samples(split2.validation) +
             Dataset.num_samples(split2.test) == 4

    split3 = Dataset.split(ds, val_split: 0.0, test_split: 0.0, shuffle: false)
    assert Dataset.num_samples(split3.train) == 4
    assert split3.validation == nil

    shuffled = Dataset.shuffle(ds, seed: 7)
    assert Dataset.num_samples(shuffled) == 4

    stats = Dataset.stats(ds)
    assert stats.num_samples == 4
    assert stats.input_shape == {4, 2}

    {i2, t2} = Dataset.to_tuple(ds)
    assert is_struct(i2, Nx.Tensor)
    assert is_struct(t2, Nx.Tensor)

    ds_from_tuple = Dataset.from_tuple({inputs, targets})
    assert Dataset.num_samples(ds_from_tuple) == 4

    ds_samples = Dataset.from_samples([{[1.0, 2.0], [0.0]}, {[3.0, 4.0], [1.0]}])
    assert Dataset.num_samples(ds_samples) == 2

    mapped =
      ds
      |> Dataset.map_inputs(fn x -> Nx.multiply(x, 2) end)
      |> Dataset.map_targets(fn y -> y end)

    assert Dataset.num_samples(mapped) == 4

    assert [0, 1, 2] == Dataset.shuffled_indices(3, 0) |> Enum.sort()

    # error branches
    assert_raise ArgumentError, fn -> Dataset.new(Nx.tensor([1.0, 2.0]), Nx.tensor([1.0])) end
    assert_raise ArgumentError, fn -> Dataset.new(Nx.tensor([[1.0], [2.0]]), Nx.tensor([1.0])) end
  end

  test "training checkpoint and params save/load and normalize/evaluate errors" do
    tmp = Path.join(System.tmp_dir!(), "training_cov_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)

    try do
      params = %{w: Nx.tensor([1.0, 2.0]), b: Nx.tensor([0.5])}
      path = Path.join(tmp, "params.nx")

      assert :ok == Training.save_params(params, path)
      assert {:ok, loaded} = Training.load_params(path)
      assert Nx.to_flat_list(loaded.w) == [1.0, 2.0]

      assert {:error, _} = Training.load_params(Path.join(tmp, "missing.nx"))

      ckpt = Path.join(tmp, "checkpoint.bin")
      assert :ok == Training.save_checkpoint(ckpt, %{model: :fake, params: params}, %{epoch: 1})
      assert {:ok, payload} = Training.load_checkpoint(ckpt)
      assert payload.version == 1
      assert payload.metadata.epoch == 1

      File.write!(Path.join(tmp, "bad.bin"), :erlang.term_to_binary(%{version: 2}))

      assert {:error, "Unsupported checkpoint version: 2"} =
               Training.load_checkpoint(Path.join(tmp, "bad.bin"))

      File.write!(Path.join(tmp, "bad2.bin"), :erlang.term_to_binary(%{nope: true}))

      assert {:error, "Invalid checkpoint format"} =
               Training.load_checkpoint(Path.join(tmp, "bad2.bin"))

      File.write!(Path.join(tmp, "corrupt.bin"), "not-a-term")
      assert {:error, _} = Training.load_checkpoint(Path.join(tmp, "corrupt.bin"))

      # evaluate error branches
      assert {:error, msg} =
               Training.evaluate(%{not: :a_model}, nil, {Nx.tensor([[1.0]]), Nx.tensor([[1.0]])})

      assert is_binary(msg)

      # train invalid model error path
      assert {:error, msg2} =
               Training.train(%{not: :a_model}, {Nx.tensor([[1.0]]), Nx.tensor([[1.0]])})

      assert is_binary(msg2)

      assert {:error, _} =
               Training.fine_tune(%{not: :a_model}, nil, {Nx.tensor([[1.0]]), Nx.tensor([[1.0]])})
    after
      File.rm_rf!(tmp)
    end
  end

  test "vocabulary build/encode/decode/save/load and edge cases" do
    texts = ["hello world", "hello dala", "world of ml", ""]
    vocab = Vocabulary.build(texts, max_vocab_size: 100, min_frequency: 1)

    assert %Vocabulary{} = vocab
    assert length(vocab.tokens) > 0
    assert Map.has_key?(vocab.token_to_id, "hello")
    assert vocab.token_to_id["hello"] != nil
    hello_id = vocab.token_to_id["hello"]
    assert Enum.at(vocab.tokens, hello_id) == "hello"
    assert is_integer(Vocabulary.unk_id(vocab))
    assert is_integer(Vocabulary.pad_id(vocab))

    ids = Vocabulary.encode("hello unknown_token world", vocab, max_len: 6)
    assert is_list(ids)
    assert Enum.all?(ids, &is_integer/1)

    ids2 = Vocabulary.encode("hello", vocab, max_len: 2)
    assert is_list(ids2)

    decoded = Vocabulary.decode(ids, vocab)
    assert is_binary(decoded)

    decoded2 = Vocabulary.decode(ids, vocab, skip_special: false)
    assert is_binary(decoded2)

    tmp = Path.join(System.tmp_dir!(), "vocab_#{System.unique_integer([:positive])}.json")

    try do
      assert :ok == Vocabulary.save(vocab, tmp)
      assert {:ok, loaded} = Vocabulary.load(tmp)
      assert length(loaded.tokens) == length(vocab.tokens)
      assert {:error, _} = Vocabulary.load(tmp <> ".missing")
    after
      File.rm(tmp)
    end

    vocab2 = Vocabulary.build(["a a a b"], min_frequency: 2)
    assert Map.has_key?(vocab2.token_to_id, "a")
    encoded_b = Vocabulary.encode("b", vocab2, max_len: 3)
    assert is_list(encoded_b)

    vocab3 = Vocabulary.build(["foo bar foo"], specials: %{pad: "<pad>", unk: "<unk>"})
    assert length(vocab3.tokens) >= 2
    assert Vocabulary.encode("", vocab3, max_len: 0) == []
  end
end
