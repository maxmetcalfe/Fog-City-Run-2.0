class StartItemsController < ApplicationController

  # Show all start_items
  def index
    @start_items = StartItem.all
  end

  # Show start_item by id
  def show
    redirect_to races_path
  end

  # Delete start_item
  def destroy
    @start_item = StartItem.find(params[:id])
    race = Race.find(@start_item.race_id)
    @start_item.destroy
    redirect_to race
  end

  # Edit start_item
  def edit
    @start_item = StartItem.find(params[:id])
  end

  # Create start_item
  def create
    @start_item = StartItem.new(start_item_params)
    @race = Race.find(@start_item.race_id)

    # If the race is already in progress, set the start time to equal that
    # of the first start_item
    if @race.state == "IN_PROGRESS"
      @start_item.start_time = @race.start_items.first.start_time
    else
      @start_item.start_time = DateTime.now
    end

    existing_start_item = StartItem.where(:racer_id => @start_item.racer_id, :race_id => @start_item.race_id)

    if existing_start_item.length == 1
      to_edit = existing_start_item.first
      to_edit.update(bib: start_item_params[:bib], group: start_item_params[:group])
      to_edit.save
      redirect_to race_path(@race)
    else
      if @start_item.save
        redirect_to race_path(@race)
      else
        render 'new'
      end
    end
  end

  # New start_item
  def new
    @start_item = StartItem.new
    @likely_racers = get_likely_racers(params[:race_id])
  end

  # Update start_item
  def update
    @start_item = StartItem.find(params[:id])
    race = Race.find(@start_item.race_id)
    if @start_item.update(start_item_params)
      redirect_to race_path(race)
    else
      render 'edit'
    end
  end

  # Stop race. Set finish_time
  def collect_time
    @start_item = StartItem.find(params[:id])
    @start_item.update(end_time: DateTime.now, finished: true)
    @race = Race.find(@start_item.race_id)
    finish_time = from_seconds(@start_item.end_time - @start_item.start_time)
    existing_result = Result.where(:racer_id => @start_item.racer_id, :race_id => @start_item.race_id)
    if existing_result.length == 1
      to_edit = existing_result.first
      to_edit.update(time: finish_time)
      to_edit.save!
    else
      result = Result.create(:rank => 0, :group_name => @start_item.group, :bib => @start_item.bib, :racer_id => @start_item.racer_id, :race_id => @start_item.race_id, :time => finish_time)
    end
    validate_ranks(@race.id)

    # HACK / TO DO: We can speed this up by avoiding another call to the DB.
    result = to_edit || result
    @racer = Racer.find(result.racer_id)
    @result = Result.find(result.id)

    # Call collect_time.js.erb
    respond_to do |format|
      format.json { render json: @result }
      format.js
    end
  end

  # Get a list of likely racers for a race.
  # Scores racers by time-decayed participation prior to the target race date
  # using exponential decay with a 60-day half-life over the last 2 years:
  # SUM(0.5 ^ (days_ago / 60.0)), tie-broken by most recent race date and
  # lifetime race_count, excluding those already registered.
  def get_likely_racers(race_id)
    race = Race.find_by(id: race_id)
    ref_date = (race&.date || Date.today).to_date
    lookback_cutoff = ref_date - 730.days
    already_registered = race_id.present? ? StartItem.where(race_id: race_id).pluck(:racer_id) : []

    recent_appearances = Result
      .joins(:race)
      .where("races.date >= ? AND races.date < ?", lookback_cutoff, ref_date)
      .select("DISTINCT results.racer_id, results.race_id, races.date::date AS race_date")

    score_sql = ActiveRecord::Base.sanitize_sql_array([
      "SUM(POWER(0.5, GREATEST(0, (?::date - recent_races.race_date)) / 60.0))",
      ref_date
    ])

    scope = Racer
      .joins("INNER JOIN (#{recent_appearances.to_sql}) recent_races ON recent_races.racer_id = racers.id")
      .group("racers.id")
      .order(Arel.sql("#{score_sql} DESC, MAX(recent_races.race_date) DESC, COALESCE(racers.race_count, 0) DESC, racers.id ASC"))
      .limit(20)

    scope = scope.where.not(id: already_registered) if already_registered.any?
    scope.to_a
  end

  private

  def start_item_params
    params.require(:start_item).permit(:race_id, :racer_id, :bib, :group)
  end
end
