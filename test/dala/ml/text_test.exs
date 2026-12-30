defmodule Dala.ML.Text.Test do
  use ExUnit.Case, async: true

  alias Dala.ML.Dataset
  alias Dala.ML.Text
  alias Dala.ML.Text.Vocabulary
  alias Dala.ML.Training

  defp tmp_path(name) do
    Path.join(System.tmp_dir!(), "dala_text_#{name}_#{:erlang.unique_integer([:positive])}.json")
  end

  describe "Vocabulary.build/2" do
    test "builds a word vocabulary with pad and unk special tokens" do
      vocab = Vocabulary.build(["the cat sat", "the dog sat"])

      assert vocab.mode == :word
      assert vocab.lower == true
      assert vocab.punctuation == :strip
      assert Enum.take(vocab.tokens, 2) == ["<pad>", "<unk>"]
      assert vocab.special_tokens == %{pad: 0, unk: 1}
      assert Map.has_key?(vocab.token_to_id, "the")
      assert Map.has_key?(vocab.token_to_id, "cat")
      assert Map.has_key?(vocab.token_to_id, "dog")

      assert Enum.at(vocab.tokens, 2) in ["sat", "the"] or
               Map.fetch!(vocab.token_to_id, "the") > 1
    end

    test "builds a character vocabulary that round-trips text" do
      text = "Hi there"
      vocab = Vocabulary.build(text, mode: :char)

      assert vocab.mode == :char
      assert vocab.lower == false
      assert vocab.punctuation == :keep

      ids = Vocabulary.encode(text, vocab)
      assert Vocabulary.decode(ids, vocab) == text
    end

    test "limits non-special tokens preferring the most frequent" do
      vocab = Vocabulary.build(["a a a b b c"], max_vocab_size: 2)

      assert vocab.tokens == ["<pad>", "<unk>", "a", "b"]
      assert Vocabulary.encode("c", vocab) == [Vocabulary.unk_id(vocab)]
    end

    test "supports custom special tokens and lowercasing options" do
      vocab =
        Vocabulary.build(["Hello Hello World"],
          lower: false,
          specials: [pad: "[PAD]", unk: "[UNK]", bos: "[BOS]"]
        )

      assert Enum.take(vocab.tokens, 3) == ["[PAD]", "[UNK]", "[BOS]"]
      assert vocab.special_tokens == %{pad: 0, unk: 1, bos: 2}
      assert Map.has_key?(vocab.token_to_id, "Hello")
      assert Map.has_key?(vocab.token_to_id, "World")
    end

    test "is deterministic for equal frequency tokens" do
      first = Vocabulary.build(["b a"])
      second = Vocabulary.build(["a b"])

      assert first.tokens == second.tokens
    end

    test "strips punctuation by default in word mode" do
      vocab = Vocabulary.build("hello, world!")
      assert Map.has_key?(vocab.token_to_id, "hello")
      assert Map.has_key?(vocab.token_to_id, "world")
      refute Map.has_key?(vocab.token_to_id, "hello,")
    end
  end

  describe "Vocabulary encode/decode" do
    test "encodes known tokens and maps unknown tokens to unk id" do
      vocab = Vocabulary.build(["the cat sat", "the dog sat"])

      ids = Vocabulary.encode("the cat", vocab)
      assert ids == [Map.fetch!(vocab.token_to_id, "the"), Map.fetch!(vocab.token_to_id, "cat")]

      assert Vocabulary.encode("the zebra", vocab) ==
               [Map.fetch!(vocab.token_to_id, "the"), Vocabulary.unk_id(vocab)]
    end

    test "decodes known tokens back to normalized text" do
      vocab = Vocabulary.build(["The cat, sat!"])
      ids = Vocabulary.encode("the cat sat", vocab)
      assert Vocabulary.decode(ids, vocab) == "the cat sat"
    end

    test "can keep special tokens when skip_special is false" do
      vocab = Vocabulary.build(["hello"])
      ids = [Vocabulary.pad_id(vocab)] ++ Vocabulary.encode("hello", vocab)

      assert Vocabulary.decode(ids, vocab) == "hello"
      assert Vocabulary.decode(ids, vocab, skip_special: false) == "<pad> hello"
    end
  end

  describe "Vocabulary persistence" do
    test "save/2 and load/1 round-trip tokens and settings" do
      vocab = Vocabulary.build(["the cat sat", "the dog sat"])
      path = tmp_path("vocab")

      assert Vocabulary.save(vocab, path) == :ok
      assert {:ok, loaded} = Vocabulary.load(path)

      assert loaded.tokens == vocab.tokens
      assert loaded.token_to_id == vocab.token_to_id
      assert loaded.mode == vocab.mode
      assert loaded.lower == vocab.lower
      assert loaded.punctuation == vocab.punctuation
      assert loaded.special_tokens == vocab.special_tokens
      assert Vocabulary.encode("the cat", loaded) == Vocabulary.encode("the cat", vocab)

      File.rm(path)
    end

    test "load/1 returns an error for missing files" do
      assert {:error, reason} = Vocabulary.load("/non/existent/vocab.json")
      assert reason =~ "enoent"
    end

    test "load/1 returns an error for invalid JSON" do
      path = tmp_path("invalid")
      File.write!(path, "not valid json")

      assert {:error, reason} = Vocabulary.load(path)
      assert reason =~ "Invalid vocabulary file"

      File.rm(path)
    end

    test "load/1 returns an error for unexpected schema" do
      path = tmp_path("schema")
      File.write!(path, Jason.encode!(%{"version" => 99}))

      assert {:error, reason} = Vocabulary.load(path)
      assert reason =~ "Invalid vocabulary file"

      File.rm(path)
    end
  end

  describe "sequence encoding" do
    setup do
      vocab = Vocabulary.build(["a b c d e"])
      %{vocab: vocab}
    end

    test "pads short sequences on the configured side", %{vocab: vocab} do
      ids = Vocabulary.encode("a b", vocab)

      right = Text.encode_batch(["a b"], vocab, max_length: 5, padding_side: :right)
      assert Nx.shape(right) == {1, 5}
      assert Nx.type(right) == {:s, 64}
      assert Nx.to_list(right) == [ids ++ [0, 0, 0]]

      left = Text.encode_batch(["a b"], vocab, max_length: 5, padding_side: :left)
      assert Nx.to_list(left) == [[0, 0, 0] ++ ids]
    end

    test "truncates long sequences from the configured side", %{vocab: vocab} do
      ids = Vocabulary.encode("a b c d e", vocab)

      right = Text.encode_batch(["a b c d e"], vocab, max_length: 3, truncation_side: :right)
      assert Nx.to_list(right) == [Enum.take(ids, 3)]

      left = Text.encode_batch(["a b c d e"], vocab, max_length: 3, truncation_side: :left)
      assert Nx.to_list(left) == [Enum.take(ids, -3)]
    end

    test "encodes a batch to a fixed-length tensor", %{vocab: vocab} do
      result = Text.encode_batch(["a b", "a b c"], vocab, max_length: 32)
      assert Nx.shape(result) == {2, 32}
      assert Nx.type(result) == {:s, 64}
    end

    test "produces attention masks and original lengths", %{vocab: vocab} do
      result = Text.encode_batch_with_mask(["a b", "a b c"], vocab, max_length: 5)

      assert result.lengths == [2, 3]
      assert Nx.shape(result.ids) == {2, 5}
      assert Nx.shape(result.mask) == {2, 5}
      assert Nx.to_list(result.mask) == [[1, 1, 0, 0, 0], [1, 1, 1, 0, 0]]

      left = Text.encode_batch_with_mask(["a b"], vocab, max_length: 4, padding_side: :left)
      assert Nx.to_list(left.mask) == [[0, 0, 1, 1]]
    end

    test "encode_sequence truncates and supports max_length nil", %{vocab: vocab} do
      ids = Vocabulary.encode("a b c", vocab)
      assert Text.encode_sequence("a b c", vocab) == ids
      assert Text.encode_sequence("a b c", vocab, max_length: 2) == Enum.take(ids, 2)

      assert Text.encode_sequence("a b c", vocab, max_length: 2, truncation_side: :left) ==
               Enum.take(ids, -2)
    end

    test "rejects invalid encoding options", %{vocab: vocab} do
      assert_raise ArgumentError, fn -> Text.encode_batch(["a"], vocab, max_length: 0) end
      assert_raise ArgumentError, fn -> Text.encode_batch(["a"], vocab, padding_side: :middle) end
    end
  end

  describe "labeled dataset ingestion" do
    test "from_pairs encodes texts and maps sorted string labels to integer classes" do
      pairs = [
        {"good movie", "pos"},
        {"bad movie", "neg"},
        {"good film", "pos"}
      ]

      assert {:ok, %Dataset{} = dataset} =
               Text.from_pairs(pairs, max_length: 4, padding_side: :left, truncation_side: :left)

      assert dataset.metadata.modality == :text
      assert dataset.metadata.task == :classification
      assert dataset.metadata.classes == ["neg", "pos"]
      assert dataset.metadata.label_to_index == %{"neg" => 0, "pos" => 1}
      assert dataset.metadata.max_length == 4
      assert dataset.metadata.padding_side == :left
      assert dataset.metadata.truncation_side == :left
      assert is_integer(dataset.metadata.pad_id)
      assert is_integer(dataset.metadata.unk_id)
      assert %Vocabulary{} = dataset.metadata.vocab
      assert Nx.shape(dataset.inputs) == {3, 4}
      assert Nx.type(dataset.inputs) == {:s, 64}
      assert Nx.to_list(dataset.targets) == [1, 0, 1]
    end

    test "from_pairs accepts explicit classes and label_to_index for shared mappings" do
      train = [{"good movie", "pos"}, {"bad movie", "neg"}]
      assert {:ok, train_ds} = Text.from_pairs(train, max_length: 4)

      assert {:ok, val_ds} =
               Text.from_pairs([{"great film", "pos"}],
                 vocab: train_ds.metadata.vocab,
                 classes: train_ds.metadata.classes,
                 max_length: 4
               )

      assert val_ds.metadata.classes == ["neg", "pos"]
      assert Nx.to_list(val_ds.targets) == [1]

      assert {:ok, mapped_ds} =
               Text.from_pairs([{"meh", "negative"}, {"yay", "positive"}],
                 label_to_index: %{"negative" => 0, "positive" => 1},
                 max_length: 4
               )

      assert mapped_ds.metadata.classes == ["negative", "positive"]
      assert Nx.to_list(mapped_ds.targets) == [0, 1]
    end

    test "from_pairs returns an error for unknown labels when classes are explicit" do
      assert {:error, reason} =
               Text.from_pairs([{"ok", "maybe"}], classes: ["neg", "pos"], max_length: 4)

      assert reason =~ "unknown label"
      assert reason =~ "maybe"
    end

    test "from_pairs accepts an explicit vocabulary (arity 2 and 3)" do
      pairs = [{"hello world", "a"}, {"hello there", "b"}]
      vocab = Vocabulary.build(["hello world there a b"])
      expected = Text.encode_batch(["hello world", "hello there"], vocab, max_length: 3)

      assert {:ok, dataset} = Text.from_pairs(pairs, vocab, max_length: 3)
      assert Nx.to_list(dataset.inputs) == Nx.to_list(expected)

      assert {:ok, dataset2} = Text.from_pairs(pairs, vocab)
      assert dataset2.metadata.vocab == vocab
      assert Nx.shape(dataset2.inputs) == {2, 64}
    end

    test "from_pairs returns errors for empty or invalid pairs" do
      assert {:error, reason} = Text.from_pairs([])
      assert reason =~ "empty"

      assert {:error, reason} = Text.from_pairs([{"", "pos"}])
      assert reason =~ "empty"

      assert {:error, reason} = Text.from_pairs([{:not_a_pair, "pos"}])
      assert reason =~ "must be {text, label}"
    end

    test "from_csv parses labeled CSV with default and custom columns" do
      csv = "text,label\nhello,pos\nbye,neg\n"

      assert {:ok, dataset} = Text.from_csv(csv, max_length: 3)
      assert dataset.metadata.classes == ["neg", "pos"]
      assert Nx.to_list(dataset.targets) == [1, 0]
      assert Nx.shape(dataset.inputs) == {2, 3}

      custom = "sentence,class\nhello,pos\nbye,neg\n"

      assert {:ok, custom_dataset} =
               Text.from_csv(custom,
                 text_field: "sentence",
                 label_field: "class",
                 max_length: 3
               )

      assert Nx.to_list(custom_dataset.targets) == [1, 0]
    end

    test "from_csv accepts a file path" do
      path = tmp_path("data") <> ".csv"
      File.write!(path, "text,label\nhello,pos\nbye,neg\n")
      on_exit(fn -> File.rm(path) end)

      assert {:ok, dataset} = Text.from_csv(path, max_length: 2)
      assert Nx.shape(dataset.inputs) == {2, 2}
    end

    test "from_csv returns errors for missing columns and malformed rows" do
      assert {:error, reason} = Text.from_csv("sentence,label\nhello,pos\n")
      assert reason =~ "missing required text column"

      assert {:error, reason} = Text.from_csv("text,label\n,pos\n")
      assert reason =~ "row 2"
      assert reason =~ "missing text field"

      assert {:error, reason} = Text.from_csv("text,label\nhello,pos\nbad_row\n")
      assert reason =~ "row 3"

      assert {:error, reason} = Text.from_csv("")
      assert reason =~ "CSV parse error"
    end

    test "from_jsonl skips blank lines and loads valid records" do
      jsonl =
        "{\"text\":\"hello world\",\"label\":\"pos\"}\n\n{\"text\":\"bye world\",\"label\":\"neg\"}\n"

      assert {:ok, dataset} = Text.from_jsonl(jsonl, max_length: 3)
      assert dataset.metadata.classes == ["neg", "pos"]
      assert Nx.to_list(dataset.targets) == [1, 0]
      assert Nx.shape(dataset.inputs) == {2, 3}
    end

    test "from_jsonl supports custom fields" do
      jsonl = "{\"sentence\":\"hi\",\"tag\":\"a\"}\n"

      assert {:ok, dataset} =
               Text.from_jsonl(jsonl,
                 text_field: "sentence",
                 label_field: "tag",
                 max_length: 2
               )

      assert dataset.metadata.classes == ["a"]
    end

    test "from_jsonl returns line-numbered errors for invalid JSON and missing fields" do
      assert {:error, reason} = Text.from_jsonl("{\"text\":\"hi\",\"label\":\"a\"}\nnot json\n")
      assert reason =~ "line 2"
      assert reason =~ "invalid JSON"

      assert {:error, reason} = Text.from_jsonl("{\"text\":\"hi\"}\n")
      assert reason =~ "line 1"
      assert reason =~ "missing label field"

      assert {:error, reason} = Text.from_jsonl("\n\n")
      assert reason =~ "no records"
    end
  end

  describe "classifier_model/1" do
    test "builds a model producing class logits for token tensors" do
      vocab = Vocabulary.build(["hello world there"])

      model =
        Text.classifier_model(
          vocab_size: length(vocab.tokens),
          embedding_dim: 8,
          max_length: 4,
          classes: 3
        )

      assert %Axon{} = model
      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({2, 4}, :s64), %{})
      input = Nx.tensor([[0, 1, 2, 3], [1, 2, 3, 0]], type: :s64)
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {2, 3}
    end

    test "supports max pooling and hidden units" do
      model =
        Text.classifier_model(
          vocab_size: 20,
          embedding_dim: 4,
          max_length: 3,
          classes: 2,
          pooling: :max,
          hidden_units: 6
        )

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({1, 3}, :s64), %{})
      input = Nx.tensor([[1, 2, 3]], type: :s64)
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {1, 2}
    end

    test "trains end-to-end on a labeled text dataset for one epoch" do
      pairs = [
        {"good movie", "pos"},
        {"bad movie", "neg"},
        {"good film", "pos"},
        {"bad film", "neg"}
      ]

      assert {:ok, dataset} = Text.from_pairs(pairs, max_length: 4)

      model =
        Text.classifier_model(
          vocab_size: length(dataset.metadata.vocab.tokens),
          embedding_dim: 8,
          max_length: 4,
          classes: 2,
          dropout: 0.1
        )

      result = Training.train(model, dataset, epochs: 1, batch_size: 4, task: :classification)

      assert {:ok, %{backend: :axon, history: [entry], metrics: metrics}} = result
      assert entry.epoch == 1
      assert is_number(entry.loss)
      assert is_number(metrics.loss)
    end
  end
end
