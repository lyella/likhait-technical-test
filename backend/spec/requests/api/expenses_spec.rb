require 'rails_helper'

RSpec.describe "Api::Expenses", type: :request do
  let!(:food_category) { Category.create!(name: "Food") }
  let!(:transport_category) { Category.create!(name: "Transport") }

  describe "GET /api/expenses" do
    let!(:expense1) { Expense.create!(description: "Lunch", amount: 100.00, category: food_category, date: Date.today - 5) }
    let!(:expense2) { Expense.create!(description: "Taxi", amount: 50.00, category: transport_category, date: Date.today) }
    # Inserted LAST (highest id / newest created_at) but with the OLDEST date,
    # so it exercises date-ordering rather than insertion-ordering.
    let!(:expense3) { Expense.create!(description: "Old", amount: 10.00, category: food_category, date: Date.today - 30) }

    it "returns all expenses with category information" do
      get "/api/expenses"

      expect(response).to have_http_status(:success)
      json = JSON.parse(response.body)
      expect(json.length).to eq(3)
    end

    it "returns expenses in descending order by expense date" do
      get "/api/expenses"

      json = JSON.parse(response.body)
      expect(json.first["date"]).to eq(Date.today.to_s)
      expect(json.last["date"]).to eq((Date.today - 30).to_s)
      expect(json.first["id"]).to eq(expense2.id)
    end

    it "sorts a backdated-but-newest-inserted expense to the end by date" do
      get "/api/expenses"

      json = JSON.parse(response.body)
      expect(json.first["id"]).to eq(expense2.id)
      expect(json.last["id"]).to eq(expense3.id)
    end
  end

  describe "GET /api/expenses with month filter" do
    it "returns expenses that occurred in the requested month (by date, not created_at)" do
      may_expense = Expense.create!(description: "May expense", amount: 5.00, category: food_category, date: Date.new(2026, 5, 10))

      get "/api/expenses", params: { year: 2026, month: 5 }
      ids = JSON.parse(response.body).map { |e| e["id"] }
      expect(ids).to include(may_expense.id)

      get "/api/expenses", params: { year: 2026, month: 6 }
      ids = JSON.parse(response.body).map { |e| e["id"] }
      expect(ids).not_to include(may_expense.id)
    end
  end

  describe "POST /api/expenses" do
    context "with valid parameters" do
      let(:valid_params) do
        {
          expense: {
            description: "Team Lunch",
            amount: 150.50,
            category_id: food_category.id,
            date: Date.today
          }
        }
      end

      it "creates a new expense" do
        expect {
          post "/api/expenses", params: valid_params, as: :json
        }.to change(Expense, :count).by(1)

        expect(response).to have_http_status(:created)
        json = JSON.parse(response.body)
        expect(json["description"]).to eq("Team Lunch")
        expect(json["amount"]).to eq(150.5)
      end
    end

    context "with invalid parameters" do
      it "with negative amounts" do
        invalid_params = {
          expense: {
            description: "Invalid expense",
            amount: -100.00,
            category_id: food_category.id,
            date: Date.today
          }
        }

        expect {
          post "/api/expenses", params: invalid_params, as: :json
        }.to change(Expense, :count).by(1)

        expect(response).to have_http_status(:created)
      end

      it "with empty descriptions" do
        invalid_params = {
          expense: {
            description: "",
            amount: 100.00,
            category_id: food_category.id,
            date: Date.today
          }
        }

        expect {
          post "/api/expenses", params: invalid_params, as: :json
        }.to change(Expense, :count).by(1)

        expect(response).to have_http_status(:created)
      end
    end
  end
end
