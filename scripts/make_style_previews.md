# Sample pictures for the styles
The app ships one small picture per ready-made style in `Resources/StylePreviews/<id>.jpg`.
To draw the missing ones (paid, about 2 cents each):

    MV_MAKE_PREVIEWS=1 OPENROUTER_API_KEY=… swift test --filter StylePreviewTests/testMakeShippedPreviews
