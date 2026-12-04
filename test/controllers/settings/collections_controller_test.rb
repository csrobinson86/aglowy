require "test_helper"

# Settings → Tags and collections: a collection's Edit and Delete (docs/design/settings.md, Tags and collections).
class Settings::CollectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @home = households(:home)
    sign_in identities(:head)
  end

  test "edit returns to Settings" do
    collection = collections(:head_quick_references)

    patch household_settings_collection_path(household_id: @home, id: collection), params: { collection: { name: "References", used_in: "both" } }

    assert_redirected_to household_settings_tags_path(household_id: @home)
    assert_equal [ "References", "both" ], collection.reload.values_at(:name, :used_in)
  end

  test "a refused Use in re-renders Settings' form with the message" do
    collection = collections(:head_bible_questions)

    patch household_settings_collection_path(household_id: @home, id: collection), params: { collection: { name: "Bible questions", used_in: "notes" } }, as: :turbo_stream

    assert_response :unprocessable_content
    assert_select "turbo-stream[action=replace][target=?] template", "edit_collection_#{collection.id}" do
      assert_select "label", text: "Personal study only"
      assert_select "label", text: "Notes only"
      assert_select "form[action=?]", household_settings_collection_path(household_id: @home, id: collection)
      assert_select ".FormControl-inlineValidation", text: /1 study is in this collection. Move it first./
    end
    assert collection.reload.used_in_both?
  end

  test "a name I already have shows its message once, by Name" do
    collection = collections(:head_talks)

    patch household_settings_collection_path(household_id: @home, id: collection), params: { collection: { name: "Bible questions", used_in: "studies" } }, as: :turbo_stream

    assert_response :unprocessable_content
    assert_select "turbo-stream[action=replace][target=?] template", "edit_collection_#{collection.id}" do
      assert_select ".FormControl-inlineValidation", count: 1, text: /Name has already been taken/
    end
  end

  test "delete returns to Settings and keeps its studies" do
    study = personal_studies(:head_kindness)

    assert_difference -> { Collection.count }, -1 do
      delete household_settings_collection_path(household_id: @home, id: collections(:head_talks))
    end

    assert_redirected_to household_settings_tags_path(household_id: @home)
    assert_equal "Deleted Preparing a talk. Everything in it is kept.", flash[:notice]
    assert_nil study.reload.collection
  end

  test "another person's collection: 404" do
    collection = collections(:spouse_ministry)

    patch household_settings_collection_path(household_id: @home, id: collection), params: { collection: { name: "Mine now" } }
    assert_response :not_found

    sign_in identities(:head) # a 404 doesn't keep the session
    delete household_settings_collection_path(household_id: @home, id: collection)
    assert_response :not_found
    assert_equal "Ministry", collection.reload.name
  end

  test "a child edits and deletes their own collection from Settings" do
    sign_in identities(:eli)
    collection = users(:eli).collections.add(name: "Creation", used_in: "both")

    patch household_settings_collection_path(household_id: @home, id: collection), params: { collection: { name: "Animals", used_in: "both" } }

    assert_redirected_to household_settings_tags_path(household_id: @home)
    assert_equal "Animals", collection.reload.name

    assert_difference -> { Collection.count }, -1 do
      delete household_settings_collection_path(household_id: @home, id: collection)
    end
    assert_redirected_to household_settings_tags_path(household_id: @home)
  end
end
