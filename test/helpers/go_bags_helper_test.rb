require "test_helper"

class GoBagsHelperTest < ActionView::TestCase
  test "go_bag_meta_line says where the bag is kept and who it's for, or who looks after it for a child" do
    assert_equal "Kept in the hall closet · For everyone", go_bag_meta_line(go_bags(:family), read_only: false)
    assert_equal "For Charlie", go_bag_meta_line(go_bags(:charlies), read_only: false)
    assert_equal "Kept in the hall closet · The adults keep it up to date", go_bag_meta_line(go_bags(:family), read_only: true)
  end

  test "go_bag_kept_at is nil when no one has said where" do
    assert_equal "Kept in the hall closet", go_bag_kept_at(go_bags(:family))
    assert_nil go_bag_kept_at(go_bags(:charlies))
  end

  test "go_bags_to_buy_line counts the bags with something to buy, then what needs replacing soon" do
    today = Date.new(2026, 11, 15)

    assert_equal "Across 1 bag", go_bags_to_buy_line(shopping_list(today))

    go_bag_items(:water).update!(use_by: today + 10)
    assert_equal "Across 1 bag · 1 needs replacing soon", go_bags_to_buy_line(shopping_list(today))

    go_bag_items(:batteries).update!(use_by: today + 20)
    assert_equal "Across 1 bag · 2 need replacing soon", go_bags_to_buy_line(shopping_list(today))

    go_bags(:charlies).items.create!(name: "Whistle")
    assert_equal "Across 2 bags · 2 need replacing soon", go_bags_to_buy_line(shopping_list(today))
  end

  test "go_bag_category_contents counts a category's items and the bags they're in" do
    empty = households(:home).go_bag_categories.create!(name: "First aid", position: 3)
    assert_equal "No items", go_bag_category_contents(counted(empty))

    assert_equal "1 item in 1 bag", go_bag_category_contents(counted(go_bag_categories(:water_food)))

    go_bags(:charlies).items.create!(name: "Granola bars", category: go_bag_categories(:water_food))
    assert_equal "2 items in 2 bags", go_bag_category_contents(counted(go_bag_categories(:water_food)))
  end

  test "go_bag_category_delete_line says what happens to the category's items" do
    empty = households(:home).go_bag_categories.create!(name: "First aid", position: 3)
    assert_equal "It has no items.", go_bag_category_delete_line(counted(empty))

    assert_equal "Its 1 item stays in its bag, under No category.", go_bag_category_delete_line(counted(go_bag_categories(:light_power)))

    go_bags(:family).items.create!(name: "Radio", category: go_bag_categories(:light_power))
    assert_equal "Its 2 items stay in their bag, under No category.", go_bag_category_delete_line(counted(go_bag_categories(:light_power)))

    go_bags(:charlies).items.create!(name: "Head torch", category: go_bag_categories(:light_power))
    assert_equal "Its 3 items stay in their bags, under No category.", go_bag_category_delete_line(counted(go_bag_categories(:light_power)))
  end

  private
    def shopping_list(today)
      GoBag::ShoppingList.new(households(:home).go_bags.preloaded.order(:created_at), today:)
    end

    # The category with its items_count and bags_count, as Settings → Go bags reads it.
    def counted(category)
      GoBag::Category.with_items_counts.find(category.id)
    end
end
