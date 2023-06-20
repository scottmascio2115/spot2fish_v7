# frozen_string_literal: true

module Users
  class LabelsController < ApplicationController
    before_action :set_label, only: %i[show edit update destroy]

    def index
      @labels = current_user.labels
    end

    def show; end

    def new
      @label = Label.new
    end

    def create
      @label = build_label

      if @label.save
        respond_to do |format|
          format.html { redirect_to spots_path }
          format.turbo_stream { flash.now[:notice] = 'Label was successfully created.' }
        end
      else
        render :new, status: :unprocessable_entity
      end
    end

    def destroy
      @label = current_user.labels.find(params[:id])
      @label.destroy

      respond_to do |format|
        format.html { redirect_to spots_path }
        format.turbo_stream { flash.now[:notice] = 'Label was successfully destroyed.' }
      end
    end

    private

    def set_label
      @label = current_user.labels.find(params[:id])
    end

    def label_params
      params.require(:label).permit(:name, :description)
    end

    def build_label
      current_user.labels.build(label_params.merge(user_id: [current_user.id],
                                                   color: format(
                                                     '#%06x', (rand * 0xffffff)
                                                   )))
    end
  end
end
