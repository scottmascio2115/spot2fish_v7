# frozen_string_literal: true

module Admin
  # Marketing lead capture — list collected prospects and add new ones.
  class EmailProspectsController < BaseController
    PER_PAGE = 50

    def index
      @prospect = EmailProspect.new
      @prospects = EmailProspect.order(created_at: :desc, id: :desc)
                                .page(params[:page]).per(PER_PAGE)
    end

    def create
      @prospect = EmailProspect.new(email_prospect_params)
      if @prospect.save
        redirect_to admin_email_prospects_path, notice: 'Email Prospect Created.'
      else
        redirect_to admin_email_prospects_path, alert: @prospect.errors.full_messages.to_sentence.to_s
      end
    rescue ActiveRecord::RecordNotUnique
      # A double-submit slipped past the uniqueness validation and the unique
      # index caught it: same answer the validation gives.
      redirect_to admin_email_prospects_path, alert: 'Email has already been taken'
    end

    private

    def email_prospect_params
      params.require(:email_prospect).permit(:email)
    end
  end
end
