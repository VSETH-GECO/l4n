module Admin
  class MarkdownController < AdminController
    def preview
      authorize! :access, :admin_panel
      text = params[:_json]
      # Shows what's left of the text on Discord, see Services::Discord::Markdown
      text = Services::Discord::Markdown.sanitize(text) if params[:flavor] == 'discord'
      output = view_context.tag.div(class: 'markdown-rendering') { Services::Markdown.render text }
      render json: output.to_json
    end
  end
end
