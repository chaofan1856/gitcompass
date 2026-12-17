module Admin
  # Token sign-in for the admin (see BaseController).
  class SessionsController < BaseController
    skip_before_action :authenticate!
    before_action { head :not_found unless self.class.admin_token }
    rate_limit to: 10, within: 5.minutes, only: :create,
               with: -> { redirect_to admin_login_path, alert: "尝试次数太多，请 5 分钟后再试。" }

    def new
      redirect_to safe_return_to if signed_in?
    end

    def create
      if ActiveSupport::SecurityUtils.secure_compare(params[:token].to_s.strip, self.class.admin_token)
        cookies.encrypted[:gc_admin] = { value: self.class.token_fingerprint, expires: 30.days, httponly: true,
                                         same_site: :strict, secure: request.ssl?, path: "/admin" }
        redirect_to safe_return_to, notice: "已登录。"
      else
        Rails.logger.warn("[admin] failed sign-in from #{request.remote_ip}")
        flash.now[:alert] = "令牌不正确。"
        render :new, status: :unprocessable_entity
      end
    end

    def destroy
      cookies.delete(:gc_admin, path: "/admin")
      redirect_to admin_login_path, notice: "已退出。", status: :see_other
    end

    private

    # Only paths inside the admin, never another site.
    def safe_return_to
      path = params[:return_to].to_s
      path.start_with?("/admin") && !path.start_with?("//") && !path.include?("\\") ? path : admin_root_path
    end
  end
end
