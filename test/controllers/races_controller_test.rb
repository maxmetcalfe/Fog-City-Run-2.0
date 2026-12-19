require 'test_helper'

class RacesControllerTest < ActionController::TestCase

  test "destroying a races removes related results" do
    race = Race.new(date: Date.today)
    race.save
    result1 = Result.new(rank: 1, bib: 1, racer_id: racers(:one).id, race_id: race.id, group_name: "ALL", time: "00:21:00")
    result1.save
    result2 = Result.new(rank: 2, bib: 2, racer_id: racers(:two).id, race_id: race.id, group_name: "ALL", time: "00:22:00")
    result2.save
    assert_equal 2, race.results.count
    get :destroy, id: race.id
    assert_equal 0, race.results.count
  end

  test "races in the future appear as upcoming races" do
    race = Race.new(date: Date.today.next_day(1))
    race.save
    get :index
    # The headers for both tables are present.
    assert_select "h2", "Upcoming Races"
    assert_select "h2", "Past Races"
    # The upcoming race exists only once across both tables
    assert_select "a[href=?]", race_path(race), 1
    # The upcoming race exists in the upcoming race table.
    assert_select "table:first-of-type" do
      assert_select "tr" do
        assert_select "td:nth-child(1)", race.date.to_s
      end
    end
  end

  test "race search returns expected races from query string - single result" do
    get :index, :search => "2017-05-31"
    assert_select "a[href=?]", race_path(races(:one))
  end

  test "race search returns expected races from query string - multiple results" do
    get :index, :search => "2017"
    assert_select "a[href=?]", race_path(races(:one))
    assert_select "a[href=?]", race_path(races(:two))
    assert_select "a[href=?]", race_path(races(:four))
  end

  test "save_race recalculates racers in the race and any racers with active streaks" do
    old_race = Race.create!(date: Date.today - 28.days, state: 'FINISHED')
    last_week_race = Race.create!(date: Date.today - 7.days, state: 'FINISHED')
    current_race = Race.create!(date: Date.today, state: 'STOPPED')
    # Future planned race should not prevent clearing exiting streaks.
    Race.create!(date: Date.today + 7.days, state: 'PLANNED')

    current_racer = Racer.create!(first_name: "Current", last_name: "Runner", race_count: 0, longest_streak: 0, current_streak: 0, fav_bib: 0)
    exiting_racer = Racer.create!(first_name: "Exiting", last_name: "Runner", race_count: 1, longest_streak: 1, current_streak: 1, fav_bib: 17)
    stale_racer = Racer.create!(first_name: "Stale", last_name: "Streak", race_count: 1, longest_streak: 1, current_streak: 1, fav_bib: 10)

    Result.create!(rank: 1, bib: 42, racer: current_racer, race: current_race, group_name: "ALL", time: "00:20:00.0")
    Result.create!(rank: 1, bib: 17, racer: exiting_racer, race: last_week_race, group_name: "ALL", time: "00:22:00.0")
    Result.create!(rank: 1, bib: 10, racer: stale_racer, race: old_race, group_name: "ALL", time: "00:25:00.0")

    put :save_race, params: { id: current_race.id }, session: { user_id: users(:marlin).id }

    assert_redirected_to current_race
    assert_equal 'FINISHED', current_race.reload.state
    assert_equal 1, current_racer.reload.current_streak
    assert_equal 1, current_racer.race_count
    assert_equal 0, exiting_racer.reload.current_streak
    assert_equal 0, stale_racer.reload.current_streak
  end
end
